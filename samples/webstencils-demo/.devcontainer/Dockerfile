FROM radstudio/paserver:florence
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    git tzdata libsqlite3-dev \
 && rm -rf /var/lib/apt/lists/*

# Replace PAServer with the build that exactly matches the IDE version.
# Copy LinuxPAServer37.0.tar.gz from your IDE's linuxlaunch folder into
# this .devcontainer/ directory before running `docker compose build`.
COPY LinuxPAServer37.0.tar.gz /tmp/paserver.tar.gz
RUN cp /paserver/paserver_docker.sh /tmp/ \
 && rm -rf /paserver/* \
 && tar xzf /tmp/paserver.tar.gz --strip-components=1 -C /paserver \
 && mv /tmp/paserver_docker.sh /paserver/ \
 && ln -sf /lib/x86_64-linux-gnu/libpython3.10.so.1 /paserver/lldb/lib/libpython3.so \
 && rm /tmp/paserver.tar.gz
