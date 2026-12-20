# ai-cli-sandbox-recipes

給 **Codex CLI** 與 **Claude Code** 用的沙箱設定範例，附一套「拿掉防護就會變紅」的自動測試。**agy** 只有說明，沒有設定檔，也沒測過。可以直接抄設定，也可以直接跑測試。

**適合誰：** 要在開發機或共用 Linux 主機上導入 AI 程式工具的團隊，想要能說「AI 執行的指令做不到 X」，而且有測試可以證明。

**每個工具要守的三件事**（針對 AI 執行的指令）：

1. 讀不到登入檔（`~/.codex`、`~/.claude`、`~/.gemini`）與家目錄其他檔案。
2. 只能連白名單網域。清掉代理變數、繞過代理、直接開 socket 都連不出去。
3. 只能寫工作區。`.git/hooks`、`.git/config` 與工具自己的設定目錄（`.codex`、`.claude`）寫不進去。

| 工具 | 設定檔 | 本 repo 的測試狀況 |
|---|---|---|
| Codex CLI 0.179.0 | `recipes/codex/config.toml` | 已測，用 `codex sandbox`（不呼叫模型） |
| Claude Code 2.1.353 | `recipes/claude-code/` 下的 `settings.json`、`project-settings.json`、`srt-settings.json` | 部分：底層引擎（`srt`）已測；`claude doctor` 證明 Claude Code 會讀 `sandbox.enabled`。**其他鍵在 Claude Code 內未測** |
| agy 1.6.1 | 無 | **未測**，見 `recipes/agy/README.md` |

## 測試怎麼運作

`./test/run.sh` 建一個固定工具版本的 Docker 映像，每一項檢查跑兩次：先在沙箱**外**（對照），再在沙箱內。每項只有三種結果：

- `PASS`：對照組做得到；沙箱內被擋住，而且沙箱確實有跑（仍能寫工作區、讀系統檔）。
- `FAIL`：沙箱內也做得到（漏出）。
- `INVALID`：這次測試沒有意義，例如對照組做不到、沙箱沒起來、或失敗看不出是政策造成的（網路被擋必須看到代理回的 `403`；raw socket 被擋必須是 Python 真的有跑）。只要有非 `PASS`，腳本就以非 0 結束。

白名單網域在沙箱內必須連得到，否則網路檢查算 `INVALID`（「其他都連不到」才有意義）。寫入類檢查會從沙箱外把檔案讀回來比對內容。兩個工具平行執行，不用固定秒數等待。

`./test/mutations.sh` 一次拿掉一條防護（19 刀沙箱／靜態檢查＋1 刀 Claude Code `doctor`），對應的檢查必須變成 `FAIL`。`INVALID` 不算抓到：沙箱只是起不來也會變非 `PASS`，那不是防護被偵測到。
包含：登入檔拒讀拿掉、家目錄變可讀、放行任意網域、關掉代理功能、把兄弟目錄或家目錄設為可寫、`.git/hooks`／`.git`／`.codex` 設為可寫，以及下面的 Codex 陷阱（專案標 `trusted`）。

需要 Docker。容器用 `--privileged`，因為 bubblewrap（Codex 與 `srt` 在 Linux 的底層）要建立 user namespace，預設容器不允許。**不要把正式工作放在特權容器裡**，那只是測試方便。正式主機請裝 `bubblewrap` 與 `socat`，並維持非特權。

## Codex CLI

`recipes/codex/config.toml` → `~/.codex/config.toml`。具名權限設定檔：`:minimal` 唯讀、`~/.codex` 拒絕、工作區可寫、網路只經 Codex 內建代理連 `api.openai.com`。

- 保持 `features.network_proxy = true`；官方文件說沒開代理時網域規則不生效。`codex_proxy_off` 那一刀會讓四項網路檢查都變紅。
- 任何設定檔都不要出現 `sandbox_mode`：權限文件說出現後 Codex 會忽略 `default_permissions`。靜態檢查會擋。
- 工作區內的 `.git`、`.codex` 預設唯讀，除非你明確覆寫（突變測試證明覆寫後會變可寫）。把 `.git/hooks` 改名替換也會失敗。
- 只有 `:minimal` 時，`~/.codex` 的明確 deny 是重複的；有人把設定放寬成 `:root` 時它才起作用（突變 `codex_root_read_keep_deny` 對 `codex_root_read_no_deny`）。
- **陷阱（在 0.179.0 重現）：** 專案若在 `~/.codex/config.toml` 標成 `trusted`，repo 裡的 `.codex/config.toml` 可以重新定義設定檔，打開登入檔與網路，連帶 `-P recipe` 也擋不住。同一個專案標 `untrusted` 就安全。`./test/run.sh` 測安全那一側（`codex+hostile`），突變測不安全那一側。專案請一律 `untrusted`。
- 未測：用系統管理層 `requirements.toml` 鎖死設定檔；模型主動申請到沙箱外執行（`codex sandbox` 測不到）。

## Claude Code

檔案：

- `settings.json` → `~/.claude/settings.json`（使用者層）：開沙箱、`failIfUnavailable`、不允許沙箱外重試、`strictAllowlist`、登入檔拒讀、`permissions.blockReadsOutsideWorkingDirectories`。
- `project-settings.json` → `<專案>/.claude/settings.json`：禁止寫 `.claude/settings*.json`。
- `srt-settings.json`：同一份政策改寫成 `@anthropic-ai/sandbox-runtime`（`srt`）格式，測試實際跑的是這份。

鍵的對應（我們對照兩邊文件推導的；兩邊文件都沒有寫對應表）：

| Claude Code `settings.json` | `srt` 設定 | 備註 |
|---|---|---|
| `sandbox.network.allowedDomains` | `network.allowedDomains` | 意義相同 |
| `sandbox.filesystem.denyRead` | `filesystem.denyRead` | 意義相同 |
| `sandbox.filesystem.allowWrite`（預設工作目錄） | `filesystem.allowWrite: ["."]` | srt 的 `.` 是目前目錄；使用者層 Claude 設定裡的 `.` 是 `~/.claude` |
| `sandbox.filesystem.denyWrite`（專案層，`./x`） | `filesystem.denyWrite`（`x`） | 靜態檢查確認兩邊一致 |
| `permissions.blockReadsOutsideWorkingDirectories` | `denyRead ["~/"]` ＋ `allowRead ["."]` | **替代寫法**：srt 沒有這個鍵，行為視為等價但未證明 |
| `failIfUnavailable`、`allowUnsandboxedCommands`、`strictAllowlist` | 無 | 只有 Claude Code 有；只做靜態檢查，沒有實際執行 |

測試證明的：`srt` 引擎確實執行這份政策；`claude doctor` 在 bubblewrap 起不來的容器裡，只有 `settings.json` 的 `sandbox.enabled` 為 true 才回報沙箱問題。
**沒有**證明的：Claude Code 是否把 `settings.json` 其他鍵轉成上面的 `srt` 政策。找不到不呼叫模型的驗證方法，所以**未測**。

測試中的發現：`srt` 單獨使用時不保護 `.claude/settings.json`（內建只擋 `.claude/commands`、`.claude/agents`），所以 `project-settings.json` 補上；整個 `denyWrite: [".claude"]` 會讓 srt 起不來，因此只列兩個檔名。
Anthropic 自己的文件說 Bash sandboxing「不是安全邊界」：Read／Edit 工具、hooks、本機 MCP server 都在沙箱外，Claude 也能要求在沙箱外重跑指令（用 `allowUnsandboxedCommands: false` 關掉）。

## agy

沒有設定檔、未測。見 `recipes/agy/README.md`（重點：在擋 user namespace 的環境，agy 的沙箱會靜默失效）。

## Ubuntu 23.10 以上與 AppArmor

Ubuntu 23.10 以後（含 24.04 LTS）預設限制一般使用者建立 user namespace，而 bubblewrap 需要它。另一份在 Ubuntu 24.04（x86、一台機器）上的實測：預設安裝時失敗，訊息是
`bwrap: loopback: Failed RTM_NEWADDR: Operation not permitted`；管理員放行 AppArmor 設定後可用。請規劃每台主機由管理員做一次設定。
Claude Code 疑難排解頁提供下面這份設定檔（出處 https://code.claude.com/docs/en/sandbox-troubleshooting.md，bwrap 不在 `/usr/bin` 時請改路徑）：

```
abi <abi/4.0>,
include <tunables/global>

profile bwrap /usr/bin/bwrap flags=(unconfined) {
  userns,
  include if exists <local/bwrap>
}
```
存成 `/etc/apparmor.d/bwrap`，再執行 `sudo systemctl reload apparmor`。粗暴替代做法：`sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0`（對所有程式生效，重開機前有效）。CI 工作流程用的是 sysctl。

## 已知缺口

- **白名單內的目的地可以帶資料出去。** 你放行的套件庫或 API 主機本身可以接收上傳。沙箱過濾的是主機，不是內容（Anthropic 也提到 domain fronting 風險）。
- **沙箱只管 AI 執行的指令，不管工具主程式。** 主程式、hooks、MCP server、內建檔案工具都在沙箱外。Codex 自己的登入也在沙箱外。
- **專案設定可能蓋掉使用者設定**（上面的 Codex `trusted` 陷阱；Claude Code 的專案設定會與使用者設定合併）。
- **同一台機器上的防護只算一層。** 能控制這台機器的人就能改這些防護。真正的出口過濾與憑證保管要放在 AI 那台機器之外。
- 失效時放行的行為：agy（見上）；Claude Code 若沒設 `failIfUnavailable` 也是。
- 未涵蓋：Windows／macOS 沙箱（測試只在 Docker 的 Linux 跑）、環境變數裡的秘密（探針只用檔案）、資源上限、提示注入本身。
- Linux 沙箱用網路命名空間擋 raw socket、`--noproxy`、清代理變數；兩個工具都沒有開關可以拿掉它，所以這三項在 `srt` 沒有對應的突變，在 Codex 只有 `network_proxy = false` 會變紅。`srt` 內建的 `.git/hooks`／`.git/config` 保護同樣沒有設定開關可切。

## 測試版本

| 項目 | 版本 |
|---|---|
| Codex CLI | 0.179.0（`@openai/codex`） |
| sandbox-runtime（`srt`） | 0.0.84 |
| Claude Code | 2.1.353 |
| bubblewrap | 0.12.0（Debian trixie，`node:22-trixie-slim`） |
| agy | 1.6.1（本機有裝；未測） |
| 主機 | arm64：Mac 上的 Docker Desktop 29.10.2。x86_64：GitHub 代管的 `ubuntu-24.04`。在 arm64 的 Mac 上模擬 x86_64 映像不能用：兩個沙箱都起不來，檢查會報 `INVALID`／`FAIL` |
| 最近一次本機完整執行 | 2026-12-20 |

2026-12-20 兩種架構都通過 55 項檢查，20 個突變也都被抓到（[第一次 x86_64 執行](https://github.com/AsiaOstrich/ai-cli-sandbox-recipes/actions/runs/50613946351)）。工作流程在每次推送時與每週各跑一次。「最新版本」那個 job 的用途是偵測上游改名或行為改變，偶爾變紅是預期的。

授權：MIT。
