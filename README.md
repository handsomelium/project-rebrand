# project-rebrand

> 一键把开源 Java / Maven 项目改成「自己的项目」——包名、类名前缀、项目标识、作者、公司品牌、根目录名，一次改完。

Windows 单文件图形工具（也可命令行 / 纯脚本调用），**无需安装任何运行环境**（.NET Framework 4.x 与 PowerShell 5.1 是 Windows 自带的）。

---

## 它解决什么问题

把 RuoYi、JeecgBoot 之类的开源脚手架拿来二次开发时，真正麻烦的不是改代码，而是「去痕迹」：

- `com.ruoyi` 散落在 package、import、pom、yml、xml、sql、前端 `.env` 里，还有 `src/main/java/com/ruoyi` 这个物理目录；
- `ruoyi` 是 artifactId、模块目录名、配置项、banner、数据库名；
- `@author zhangsan` 在几千个文件里；
- 根目录还叫 `ruoyi`；
- `.git` 里全是原作者的提交历史。

手工改一遍要半天，还容易漏。本工具把这些收敛成一次扫描 + 一次执行，**改前自动整包备份**。

## 功能

| 能力 | 说明 |
| --- | --- |
| 包名 | `com.ruoyi` → `com.liu`：代码、配置、SQL，并**移动** `com/ruoyi` 物理目录（含 `com/ruoyi`、`com\ruoyi` 两种写法） |
| 类名前缀 | `RuoYi` → `Liu`：类名与文件名同步（`RuoYiApplication.java` → `LiuApplication.java`） |
| 项目标识 | `ruoyi` → `ruoyi-plus`：artifactId、模块目录、配置、banner、前端 `.env`；自动派生 `RUOYI`→`RUOYI_PLUS`、`Ruoyi`→`RuoYiPlus` |
| 作者 | `@author zhangsan` → `lisi`（含 javadoc 注释） |
| 公司/品牌 | `若依` → `某某科技` 等任意品牌文字 |
| 自定义替换 | 每行一条 `旧内容=新内容`，补充任意痕迹 |
| 根目录改名 | `ruoyi` → `ruoyi-plus`，最后一个动作，自动重试 3 次 |
| 清理 | 可选删除 `.git`（脱离原仓库历史）、`.github` |
| 备份 | 执行前自动打包 zip 到项目旁边（排除 `.git`/`target`/`node_modules` 等） |

## 快速开始

### 方式一：图形界面（推荐）

1. 把 `项目改名工具.exe`（或 `一键项目改名.bat` + `project-rebrand.ps1`）复制到**项目根目录**（与根 `pom.xml` 同级）。
2. 关闭正在占用该项目的 IDE / 终端 / 正在运行的服务。
3. 双击运行。工具会自动识别：包名（pom `groupId`）、作者（`@author` 众数）、项目标识（根目录名）。
4. 填写新值 —— **留空即不改该项**。
5. 点「扫描预览」核对规则、文件清单、替换处数。
6. 点「开始修改」。

类名前缀只在所有启动类（`*Application.java`）前缀一致、或某前缀占 2/3 以上时才自动填写；多模块前缀各不相同时留空并提示。

### 方式二：命令行

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File project-rebrand.ps1 -Cli `
  -OldPackage com.ruoyi -NewPackage com.liu `
  -OldClassPrefix RuoYi -NewClassPrefix Liu `
  -OldKeyword ruoyi  -NewKeyword ruoyi-plus `
  -OldAuthor zhangsan -NewAuthor lisi `
  -OldCompany 若依    -NewCompany 某某科技 `
  -NewRootName ruoyi-plus -RemoveGit -RemoveGithub
```

`exe` 支持同样参数（会另开控制台窗口显示输出）。

| 参数 | 说明 |
| --- | --- |
| `-OldPackage` / `-NewPackage` | 包名，如 `com.ruoyi` → `com.liu` |
| `-OldClassPrefix` / `-NewClassPrefix` | 类名/文件名前缀，如 `RuoYi` → `Liu` |
| `-OldKeyword` / `-NewKeyword` | 项目标识（小写），如 `ruoyi` → `ruoyi-plus` |
| `-OldAuthor` / `-NewAuthor` | 作者，如 `zhangsan` → `lisi` |
| `-OldCompany` / `-NewCompany` | 公司/品牌文字 |
| `-NewRootName` | 新根目录名（最后执行） |
| `-CustomPairs` | 自定义替换，`旧=新`，可多条 |
| `-WhatIf` | 只预览，不改任何文件 |
| `-NoBackup` | 跳过备份 |
| `-NoRenameFiles` | 不改文件/目录名 |
| `-RemoveGit` / `-RemoveGithub` | 删除 `.git` / `.github` |
| `-SelfTest` | 只构建界面后退出（自检用） |

退出码：`0` 成功 / `10` 成功且需由启动器完成根目录改名 / 其它为失败。

## 工作原理

1. **扫描**：栈式遍历项目，跳过二进制与 `.git`/`.svn`/`target`/`node_modules`/`.idea`/`dist`/`build`/`out`/`bin`/`logs`/`.rebrand_tmp` 等目录。
2. **编码保持**：逐文件识别 UTF-8 / UTF-8 BOM / UTF-16 / GBK(936)，按**原编码**写回，中文不会乱码。
3. **规则合成**：包名（含 `com/ruoyi`、`com\ruoyi` 路径变体）→ 类名前缀 → 项目标识（小写 / 大写 / 首字母大写）→ 作者 → 公司 → 自定义。
4. **单遍替换**：所有旧词按长度降序拼成一个正则，一遍扫描 + 计数，**不会二次替换**（`ruoyi`→`ruoyi-plus` 不会变成 `ruoyi-plus-plus`）。
5. **落盘顺序**：备份 → 写文件 → 移动包目录（浅到深，目标存在则合并）→ 重命名文件/目录（深度降序）→ 删除 `.git`/`.github` → 交接根目录改名。

## 安全设计

- **改前备份**：robocopy 暂存 → zip 到项目同级目录 `<项目名>_backup_<时间戳>.zip`；压缩失败自动回退为文件夹备份。失败即中止，**不会改到一半**。
- **先预览后执行**：`扫描预览` / `-WhatIf` 只统计不落盘。
- **二进制不动**：`.jar`/`.class`/图片/字体/压缩包等一律跳过。
- **工具自排除**：exe / bat / ps1 / 使用说明 不会被扫描和改名。
- **临时目录自动降级**：`%TEMP%` → `%LOCALAPPDATA%\RebrandTool` → 项目内 `.rebrand_tmp`，被低权限/受限环境困住也能跑。
- **根目录改名交接**：改名助手 `rebrand_finish.bat` 写在项目**外部**（TEMP，或项目上级目录），避免「改完自己的目录后脚本读不到自己」；执行完自删。
- **失败可诊断**：启动失败写 `rebrand_error.log`，运行日志写本次工作目录 `launcher.log`。

## 常见问题

**`robocopy 备份失败，退出码 16`** — 旧版本在 `%TEMP%` 不可写时仍把暂存写到 TEMP。当前版本会自动选择可写目录，并把 robocopy 输出写进日志。

**`读取失败，跳过：xxx.log（正由另一进程使用）`** — 该文件被运行中的服务占用。日志类文件跳过无影响；改名前先停服务可避免。

**根目录没改名** — 通常是 IDE / 资源管理器 / 终端占用了该目录。关闭后工具会重试 3 次，仍失败可手动改名。

**自动只识别出一个作者** — 工具取 `@author` 的**众数**。项目里有多个作者时，其余名字需要在「自定义替换」里逐条补充（如 `yezt=你的名字`）。

**关键字是子串替换** — `iems` 会命中 `siemens` 里的 `iems`。选关键字时先在预览清单里核对。

**不要重复运行** — 新标识包含旧标识时（`ruoyi` → `ruoyi-plus`），第二次运行会叠加成 `ruoyi-plus-plus`。

## 改完还要做什么

1. 用 IDE 重新打开项目、重新导入 Maven；
2. `mvn clean compile` 验证；
3. 检查 `banner.txt`、`README`、`LICENSE`、前端 `.env`；
4. **LICENSE 不会自动替换**：商用前自行确认原开源协议义务并更换署名/协议；
5. 数据库脚本与定时任务 `invokeTarget` 里的类路径已随包名替换，导入前再核对。

## 构建 exe

```bat
build-exe.bat
```

用 Windows 自带的 `csc.exe`（.NET Framework 4.x）编译，**无需安装任何环境**。`Launcher.cs` 把 `project-rebrand.ps1` 作为嵌入资源打进 exe，运行时释放到一次性工作目录再调用 PowerShell —— 所以单文件即可分发。

## 文件结构

```
project-rebrand/
├─ 项目改名工具.exe   单文件图形工具（内嵌脚本）
├─ 一键项目改名.bat   双击入口（调用同目录 ps1）
├─ project-rebrand.ps1  全部功能源码（PowerShell）
├─ Launcher.cs       exe 启动器源码（C#）
├─ build-exe.bat     重新生成 exe
└─ 使用说明.txt      逐项使用说明
```

## License

MIT
