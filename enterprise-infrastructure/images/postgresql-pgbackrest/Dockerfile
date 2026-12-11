FROM postgres:16.6-bookworm

USER root
RUN apt-get update \
    && apt-get install -y --no-install-recommends pgbackrest ca-certificates \
    && pgbackrest version \
    && rm -rf /var/lib/apt/lists/*

USER postgres
