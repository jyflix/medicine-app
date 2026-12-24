# Build this from the root of the repository, because the server shares packages/pillion_core
# with the app:
#
#   docker build -f server/Dockerfile -t pillion-server .

FROM dart:3.14 AS build
WORKDIR /src
COPY packages/pillion_core packages/pillion_core
COPY server server
WORKDIR /src/server
RUN dart pub get --enforce-lockfile \
 && dart compile exe bin/server.dart -o /pillion-server \
 && mkdir /data

# Nothing but the program, the few system files it needs, and the time zones.
FROM scratch
COPY --from=build /runtime/ /
COPY --from=build /usr/share/zoneinfo /usr/share/zoneinfo
COPY --from=build /pillion-server /pillion-server
COPY --from=build --chown=10001:10001 /data /data
USER 10001:10001
ENV DATA_DIR=/data
VOLUME /data
EXPOSE 8080
ENTRYPOINT ["/pillion-server"]
