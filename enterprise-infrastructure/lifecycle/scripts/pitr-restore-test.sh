#!/usr/bin/env bash
# Isolated PITR test: creates a disposable namespace/PVC/pod; never mounts production PGDATA.
set -Eeuo pipefail
set +x
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; source "$HERE/pitr-common.sh"
require kubectl; require date
: "${PITR_TARGET_TIME:?Set PITR_TARGET_TIME as an explicit UTC timestamp, e.g. 2026-12-11 00:00:00+00}"
: "${POSTGRES_BACKUP_BUCKET:?Set POSTGRES_BACKUP_BUCKET}"
: "${PGRESTORE_TEST_IMAGE:?Set PGRESTORE_TEST_IMAGE to the verified pgBackRest PostgreSQL image}"
: "${PGRESTORE_TEST_ROLE_ARN:?Set PGRESTORE_TEST_ROLE_ARN to the EKS IRSA role ARN}"
: "${PGRESTORE_TEST_STORAGE_CLASS:=pitr-restore-delete}"
: "${PGRESTORE_TEST_STORAGE:=10Gi}"
: "${PGRESTORE_TEST_NAMESPACE:=pitr-restore-test}"
: "${RESTORE_VALIDATION_SQL:?Set RESTORE_VALIDATION_SQL to a meaningful application-data assertion}"
PITR_TARGET_TIME_PG="$(date -u -d "$PITR_TARGET_TIME" '+%Y-%m-%d %H:%M:%S+00')"
python3 - "$PITR_TARGET_TIME" <<'PY'
import sys,datetime
s=sys.argv[1].replace('Z','+00:00')
d=datetime.datetime.fromisoformat(s)
if d.tzinfo is None or d.utcoffset()!=datetime.timedelta(0): raise SystemExit('PITR_TARGET_TIME must include UTC timezone (+00:00 or Z)')
PY
kubectl get namespace "$PGRESTORE_TEST_NAMESPACE" >/dev/null 2>&1 && { echo "Namespace $PGRESTORE_TEST_NAMESPACE already exists; refusing to overwrite it" >&2; exit 1; }
cleanup(){ if [[ "${KEEP_PITR_TEST:-false}" != true ]]; then kubectl delete namespace "$PGRESTORE_TEST_NAMESPACE" --wait=true >/dev/null 2>&1 || true; kubectl delete storageclass "$PGRESTORE_TEST_STORAGE_CLASS" >/dev/null 2>&1 || true; fi; }
trap cleanup EXIT
kubectl create namespace "$PGRESTORE_TEST_NAMESPACE"
# Dedicated disposable StorageClass: the restore-test PVC must not leak an EBS volume.
cat <<SC | kubectl apply -f -
apiVersion: storage.k8s.io/v1
kind: StorageClass
metadata:
  name: "$PGRESTORE_TEST_STORAGE_CLASS"
provisioner: ebs.csi.aws.com
reclaimPolicy: Delete
volumeBindingMode: WaitForFirstConsumer
parameters:
  type: gp3
  encrypted: "true"
SC
kubectl create serviceaccount postgresql-restore -n "$PGRESTORE_TEST_NAMESPACE"
kubectl annotate serviceaccount postgresql-restore -n "$PGRESTORE_TEST_NAMESPACE" "eks.amazonaws.com/role-arn=$PGRESTORE_TEST_ROLE_ARN"
# Copy the live pgBackRest config and password secret; the restore pod uses its own empty PVC.
kubectl get configmap pgbackrest-config -n "$POSTGRES_NAMESPACE" -o yaml | sed "/^  namespace:/d; /^  resourceVersion:/d; /^  uid:/d; /^  creationTimestamp:/d; /^  managedFields:/,/^[^ ]/d" | sed "s/name: pgbackrest-config/name: pgbackrest-config/" | kubectl apply -n "$PGRESTORE_TEST_NAMESPACE" -f -
kubectl get secret postgresql-auth -n "$POSTGRES_NAMESPACE" -o json | python3 -c 'import json,sys; d=json.load(sys.stdin); d["metadata"]={"name":"postgresql-auth","namespace":sys.argv[1]}; [d["metadata"].pop(k,None) for k in ("uid","resourceVersion","creationTimestamp","managedFields")]; print(json.dumps(d))' "$PGRESTORE_TEST_NAMESPACE" | kubectl apply -f -
cat <<YAML | kubectl apply -n "$PGRESTORE_TEST_NAMESPACE" -f -
apiVersion: v1
kind: PersistentVolumeClaim
metadata: {name: pitr-restore-data}
spec:
  accessModes: [ReadWriteOnce]
  storageClassName: "$PGRESTORE_TEST_STORAGE_CLASS"
  resources: {requests: {storage: "$PGRESTORE_TEST_STORAGE"}}
---
apiVersion: v1
kind: Pod
metadata: {name: pitr-restore, labels: {app: pitr-restore}}
spec:
  restartPolicy: Never
  serviceAccountName: postgresql-restore
  securityContext: {fsGroup: 999}
  initContainers:
    - name: pgbackrest-restore
      image: "$PGRESTORE_TEST_IMAGE"
      command: ["/bin/bash", "-ec"]
      args:
        - |
          mkdir -p /var/lib/postgresql/data/pgdata
          pgbackrest --stanza="$POSTGRES_STANZA" --type=time --target="$PITR_TARGET_TIME_PG" --target-action=promote --pg1-path=/var/lib/postgresql/data/pgdata restore
          touch /var/lib/postgresql/data/pgdata/recovery.signal
      env:
        - {name: PGBACKREST_CONFIG, value: /etc/pgbackrest/pgbackrest.conf}
      volumeMounts:
        - {name: data, mountPath: /var/lib/postgresql/data}
        - {name: config, mountPath: /etc/pgbackrest, readOnly: true}
  containers:
    - name: postgres
      image: "$PGRESTORE_TEST_IMAGE"
      command: ["docker-entrypoint.sh"]
      args: ["postgres", "-c", "restore_command=pgbackrest --stanza=$POSTGRES_STANZA archive-get %f %p", "-c", "recovery_target_time=$PITR_TARGET_TIME_PG", "-c", "recovery_target_action=promote"]
      env:
        - {name: POSTGRES_PASSWORD, valueFrom: {secretKeyRef: {name: postgresql-auth, key: postgres-password}}}
        - {name: PGDATA, value: /var/lib/postgresql/data/pgdata}
        - {name: PGBACKREST_CONFIG, value: /etc/pgbackrest/pgbackrest.conf}
      ports: [{name: postgres, containerPort: 5432}]
      readinessProbe: {exec: {command: ["pg_isready", "-U", "postgres"]}, initialDelaySeconds: 15, periodSeconds: 5}
      volumeMounts:
        - {name: data, mountPath: /var/lib/postgresql/data}
        - {name: config, mountPath: /etc/pgbackrest, readOnly: true}
  volumes:
    - name: data
      persistentVolumeClaim: {claimName: pitr-restore-data}
    - name: config
      configMap: {name: pgbackrest-config}
YAML
kubectl wait -n "$PGRESTORE_TEST_NAMESPACE" --for=condition=Ready pod/pitr-restore --timeout=1800s
RECOVERY_STATE="$(kubectl exec -n "$PGRESTORE_TEST_NAMESPACE" pitr-restore -c postgres -- psql -X -U postgres -d postgres -Atc 'SELECT pg_is_in_recovery();' | tr -d '\r')"
[[ "$RECOVERY_STATE" == "f" ]] || { echo "Restored PostgreSQL has not been promoted (pg_is_in_recovery=$RECOVERY_STATE)" >&2; exit 1; }
kubectl exec -n "$PGRESTORE_TEST_NAMESPACE" pitr-restore -c postgres -- psql -X -U postgres -d postgres -v ON_ERROR_STOP=1 -c "$RESTORE_VALIDATION_SQL"
echo "PITR isolated restore passed: PostgreSQL promoted and application validation SQL succeeded."
