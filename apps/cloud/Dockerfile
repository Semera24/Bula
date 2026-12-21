# Bula cloud API image (W4). Build from the repository root, because the
# server uses packages/hub_core:
#   docker build -f apps/cloud/Dockerfile -t bula-api .
# (deploy/compose.yaml does this.) Versions are pinned; change them on
# purpose, with the tests run on the new version.

FROM dart:3.14.3 AS build
WORKDIR /src
# Dependencies first, so a code change does not download them again.
COPY packages/hub_core/pubspec.yaml packages/hub_core/
COPY apps/cloud/pubspec.yaml apps/cloud/pubspec.lock apps/cloud/
RUN cd apps/cloud && dart pub get
COPY packages/hub_core/lib packages/hub_core/lib
COPY apps/cloud/bin apps/cloud/bin
COPY apps/cloud/lib apps/cloud/lib
# Native code (AOT). `dart build cli` and not `dart compile exe`: hub_core
# depends on sqlite3, which has a build hook. The bundle carries its
# library (the cloud never opens SQLite).
RUN cd apps/cloud \
 && dart pub get --offline \
 && dart build cli -t bin/server.dart -o /out/server \
 && dart build cli -t bin/admin.dart -o /out/admin

FROM debian:bookworm-slim
# CA certificates: the server checks the telebirr receipt page over HTTPS
# and never turns certificate checks off.
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates \
 && rm -rf /var/lib/apt/lists/* \
 && useradd --system --uid 10001 --no-create-home --shell /usr/sbin/nologin bula
COPY --from=build /out/server/bundle /app/server
COPY --from=build /out/admin/bundle /app/admin
USER 10001:10001
ENV BULA_HOST=0.0.0.0 \
    BULA_PORT=8080
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=10s --start-period=30s --retries=3 \
  CMD ["/app/admin/bin/admin", "health"]
ENTRYPOINT ["/app/server/bin/server"]
