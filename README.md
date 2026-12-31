# Rivermooter-Hold

> 这是 [Rivermooter](https://github.com/Rivermooter/Rivermooter) 的一部分。整体架构、已定的事和待办见[交接文档](https://github.com/Rivermooter/Rivermooter/blob/main/HANDOFF.md)。

Rivermooter 的沙箱：bot 跑代码的地方。bot 本身（[Warden](https://github.com/Rivermooter/Warden)）在沙箱外面，通过 `run_code`、`read_file`、`write_file` 这几个工具碰沙箱。

一份装机脚本，两种用法：

- **Docker 镜像**：`Dockerfile` 在 Ubuntu 24.04 上跑 `install.sh`，Warden 用 `docker exec` 进去。
- **Instabox 快照**：开一台 Instabox 机器，跑 `install.sh`，拍成快照，以后每个 bot 从快照开一台。

## 装了什么

| 类别 | 内容 |
| --- | --- |
| Python | 系统的 python3 加一个虚拟环境 `/opt/hold/venv`（`python3`、`pip` 指向它），uv，常用库：numpy、pandas、matplotlib、scipy、sympy、requests、httpx、beautifulsoup4、lxml、pillow、openpyxl、python-docx、python-pptx、pypdf、pyyaml、rich、tabulate，还有 playwright |
| Rust | rustup 管理的 stable 工具链（minimal，加 rustfmt、clippy），装在 `/opt/hold/rust` |
| Go | 最新稳定版，装在 `/opt/hold/go`，GOPATH 是各自的 `~/go` |
| Node.js | 22.x 的最新版，从 nodejs.org 下载并校验 SHA-256，装在 `/opt/hold/node`；带 pnpm |
| C/C++ | gcc/g++、make、cmake、ninja、gdb、autoconf、automake、libtool、pkg-config、libssl-dev |
| 音视频 | ffmpeg、ffprobe |
| 无头浏览器 | Chrome Headless Shell（版本跟 Playwright 配套），见下面一节 |
| 命令行 | git、curl、wget、jq、ripgrep、fd、sqlite3、zip、unzip、xz、zstd、tree、lsof 等 |
| 字体 | Noto CJK 和彩色 emoji，画图、截图时中文不乱码（`HOLD_CJK_FONTS=0` 不装中文字体） |
| 环境说明 | `/etc/hold/AGENTS.md`，按实际装上的版本写，Warden 启动时读进系统提示词 |
| 用户 | 普通用户 `hold`，工作目录 `/workspace` |

所有入口都放在 `/usr/local/bin`，`docker exec` 这种不读 profile 的环境也能直接用。普通用户可以 `pip install`、`npm install -g`、`pnpm add`、`cargo install`、`go install`。

不装的：Bun、tmux，以及上面以外的语言。要加的话改 `install.sh`。

Go 先从 go.dev 下载并校验 SHA-256；go.dev 连不上时，改从 Go 模块代理（proxy.golang.org）取同一个版本，用 sum.golang.org 的校验和核对，和 Go 自己切换版本时的做法一样。

## 无头浏览器

用的是 Google 官方 Chrome for Testing 里的 **chrome-headless-shell**，用 Playwright 驱动。

- **和 Chrome 同一个内核**：网页兼容性和真 Chrome 一样，能截图、生成 PDF、跑 JavaScript。
- **比完整的 Chrome 小**：只留无头模式，下载包 138 MB（解压后约 290 MB），同版本完整的 Chrome 下载包是 218 MB。
- **各语言都好用**：Python 里 `playwright` 直接能用；Node.js 装 `playwright-core`，Go 用 chromedp 或 rod，都把 `HOLD_CHROME` 指向的路径传进去就行。它说的是 Chrome 的调试协议（CDP），这几个库都认。
- **版本跟 Playwright 配套**：装机脚本先用 `playwright install --only-shell chromium` 下载；Playwright 的下载站连不上时，按 Playwright 要的版本号从 Chrome for Testing 的官方存储下载同一个包。

比过的其他做法：

| 做法 | 为什么没选 |
| --- | --- |
| Playwright 默认装法（完整 Chrome 加 headless shell） | 多装一个有界面的完整 Chrome（下载包 218 MB），bot 用不上 |
| Lightpanda | 很小、很快，但还在 beta，不渲染页面，没法截图，复杂网页常常不兼容 |
| 远程浏览器服务（Browserless、Browserbase 等） | 沙箱里不用装，但按量收费，网页内容和登录信息会经过别人的服务器，断网的沙箱也用不了 |

在容器里直接启动 chrome-headless-shell 要加 `--no-sandbox`（Playwright 会自己加；chromedp 加 `chromedp.NoSandbox`）。Docker 默认的 `/dev/shm` 只有 64 MB，开大页面容易崩，建容器时加 `--shm-size 1g`。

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
  run_args: [--memory, 2g, --cpus, "2", --shm-size, 1g]
```

需要断网时加 `--network none`。

## Instabox 快照

1. 开一台机器（Instabox 控制台、CLI 或它的 MCP 都行）。免费账号只能用 `agent-browser` 这类模板（Debian 13，4 核 8 GB，系统盘 16 GB），脚本在上面能直接跑。
2. 把 `install.sh`、`check.sh` 传上去，跑 `sudo bash install.sh`。默认会建 `hold` 用户；Instabox 机器本来就有自己的用户的话，用 `sudo HOLD_USER= bash install.sh` 跳过。
3. 跑 `bash check.sh`，全部有版本号就对了。
4. 把这台机器拍成快照，取名比如 `hold-2026-12`，然后删掉这台临时机器。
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

Instabox 免费机器（`agent-browser` 模板，Debian 13）上也装过一遍，约 3 分钟，`check.sh` 全部通过，系统盘从用了 6.3 GB 变成 8.6 GB，拍成了快照 `hold-2026-12`。

Docker（Ubuntu 24.04、x86_64）里完整装过一遍，`check.sh` 全部通过：Python、Rust、Go、C++ 都编译运行了一段小程序，Playwright 截了一张带中文的图；用 `hold` 用户 `pip install`、`pnpm add`、`go install` 都能用，Go 里用 chromedp 能打开网页读标题。

整套装下来约 3 到 5 分钟（大部分时间在下载系统包），镜像约 4.8 GB。大头是：Rust 约 630 MB，Python 环境约 600 MB（其中 Playwright 自带的驱动约 170 MB），ffmpeg 和它的库约 400 MB，浏览器约 290 MB，Node.js 和 pnpm 约 270 MB，Go 约 250 MB，字体约 180 MB。不要哪一样，用顶上的环境变量关掉（`HOLD_RUST=0`、`HOLD_GO=0`、`HOLD_BROWSER=0`、`HOLD_CJK_FONTS=0`）。

## 改装机内容

想多装或少装，改 `install.sh` 顶上的环境变量，或者在它后面加步骤。脚本可以重复跑：已经装好的 Rust 和虚拟环境不会重装，Node.js、Go 会换成当前最新的版本。

## 许可证

[MIT](LICENSE)
