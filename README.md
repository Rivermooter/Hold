# Rivermooter-Hold

Rivermooter 的沙箱：bot 跑代码的地方。bot 本身（[Warden](https://github.com/Rivermooter/Warden)）在沙箱外面，通过 `run_code`、`read_file`、`write_file` 这几个工具碰沙箱。

一份装机脚本，两种用法：

- **Docker 镜像**：`Dockerfile` 在 Ubuntu 24.04 上跑 `install.sh`，Warden 用 `docker exec` 进去。
- **Instabox 快照**：开一台 Instabox 机器，跑 `install.sh`，拍成快照，以后每个 bot 从快照开一台。

## 装了什么

| 类别 | 内容 |
| --- | --- |
| Python | 系统的 python3 加一个虚拟环境 `/opt/hold/venv`（`python3`、`pip` 指向它），uv，常用库：numpy、pandas、matplotlib、scipy、sympy、requests、httpx、beautifulsoup4、lxml、pillow、openpyxl、python-docx、python-pptx、pypdf、pyyaml、rich、tabulate |
| Rust | rustup 管理的 stable 工具链（minimal，加 rustfmt、clippy），装在 `/opt/hold/rust` |
| Node.js | 22.x 的最新版，从 nodejs.org 下载并校验 SHA-256，装在 `/opt/hold/node` |
| 编译 | build-essential、cmake、pkg-config、libssl-dev |
| 命令行 | git、curl、wget、jq、ripgrep、fd、sqlite3、zip、unzip、xz、zstd、tree、lsof 等 |
| 字体 | Noto CJK，画图时中文不乱码（`HOLD_CJK_FONTS=0` 不装） |
| 用户 | 普通用户 `hold`，工作目录 `/workspace` |

所有入口都放在 `/usr/local/bin`，`docker exec` 这种不读 profile 的环境也能直接用。普通用户可以 `pip install`、`npm install -g`、`cargo install`。

## Docker

```sh
docker build -t hold .
docker run --rm hold bash /opt/hold-src/check.sh   # 检查工具都能用
```

Warden 的配置：

```yaml
sandbox:
  kind: docker
  container: hold-mybot      # 不存在时 Warden 用下面的镜像建一个
  image: hold
  run_args: [--memory, 2g, --cpus, "2"]
```

需要断网时加 `--network none`。

## Instabox 快照

1. 开一台 Ubuntu 机器（Instabox 控制台、CLI 或它的 MCP 都行）。
2. 把 `install.sh`、`check.sh` 传上去，跑 `sudo bash install.sh`。默认会建 `hold` 用户；Instabox 机器本来就有自己的用户的话，用 `sudo HOLD_USER= bash install.sh` 跳过。
3. 跑 `bash check.sh`，全部有版本号就对了。
4. 把这台机器拍成快照，取名比如 `hold-2026-12`。
5. 以后每个 bot 从这个快照开一台机器。Warden 的配置：

```yaml
mcp:
  servers:
    - name: instabox
      url: <Instabox MCP 的地址>
      headers_env: {Authorization: INSTABOX_AUTH}

sandbox:
  kind: instabox
  server: instabox
  arguments: {machine: hold-mybot}
  workdir: /workspace
```

Instabox 的工具不会交给模型，模型只能在这台机器里跑命令、读写文件。

## 试过的环境

Docker（Ubuntu 24.04、x86_64）里完整装过一遍，`check.sh` 全部通过；用 `hold` 用户 `pip install`、`npm install -g`、`cargo run` 都能用，Warden 的 Docker 沙箱能在里面跑命令、读写文件、超时杀进程。整套装下来大约 1 分钟（不算下载慢的情况），镜像约 2.9 GB（Rust 约 630 MB，Python 环境约 430 MB，Node.js 约 200 MB，中文字体约 90 MB）。

## 改装机内容

想多装或少装，改 `install.sh` 顶上的环境变量，或者在它后面加步骤。脚本可以重复跑：已经装好的 Rust 和虚拟环境不会重装，Node.js 会换成当前最新的 22.x。

## 许可证

[MIT](LICENSE)
