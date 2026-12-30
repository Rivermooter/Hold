# Rivermooter-Hold：bot 的沙箱镜像。
#   docker build -t hold .
#   docker run -d --name hold-1 hold
# Warden 用 docker exec 在里面跑命令，见 Warden 的 sandbox.Docker。
FROM ubuntu:24.04

COPY install.sh check.sh /opt/hold-src/
RUN bash /opt/hold-src/install.sh

ENV LANG=C.UTF-8 \
    RUSTUP_HOME=/opt/hold/rust/rustup \
    PLAYWRIGHT_BROWSERS_PATH=/opt/hold/ms-playwright \
    HOLD_CHROME=/usr/local/bin/chrome-headless-shell \
    PNPM_HOME=/home/hold/.local/share/pnpm \
    PIP_DISABLE_PIP_VERSION_CHECK=1 \
    PATH=/usr/local/bin:/home/hold/.cargo/bin:/home/hold/go/bin:/home/hold/.local/share/pnpm:/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin

USER hold
WORKDIR /workspace
CMD ["sleep", "infinity"]
