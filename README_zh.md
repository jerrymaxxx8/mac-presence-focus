<div align="center">

# mac-presence-focus

**坐在 Mac 前时，iPhone 上的微信、QQ 安静接收；锁屏、合盖或离开电脑后，手机自动恢复提醒。**

一个很小的 macOS 监听程序，通过 Bark 和快捷指令自动化切换 iPhone 的专注模式。

[![macOS](https://img.shields.io/badge/macOS-Apple%20silicon-1f2328?logo=apple&logoColor=white)](#运行要求)
[![iPhone 快捷指令](https://img.shields.io/badge/iPhone-Shortcuts%20%2B%20Bark-0969da?logo=apple&logoColor=white)](#2-iphone-端bark-与两条自动化)
[![Objective-C](https://img.shields.io/badge/Objective--C-native-438eff)](src/office-focus-listener.m)
[![许可证：MIT](https://img.shields.io/badge/license-MIT-2da44e)](LICENSE)

[English](README.md) · **简体中文**

[想法](#想法) · [工作原理](#工作原理) · [开关规则](#什么时候开什么时候关) · [配置](#配置步骤) · [日常使用](#日常使用) · [局限](#局限)

</div>

> [!NOTE]
> 本项目与 Apple、Bark、腾讯均无关联。它借助免费的 [Bark](https://github.com/Finb/Bark) App 和服务器发送一条静默推送，不会读取你的任何消息。

## 想法

用电脑时，微信、QQ 在 Mac 上就能看、能回。可桌上的 iPhone 还在为同样的消息一次次亮屏，既分散注意力又耗电。

手动给手机静音也行，但容易忘了改回来，离开电脑后就会漏掉消息。这个项目让切换自动完成：

- **在电脑前：** iPhone 照常接收微信、QQ 消息，但锁屏时不亮屏、不响。来电和其他所有 App 都不受影响。
- **离开电脑：** iPhone 恢复正常提醒。

## 工作原理

<p align="center"><img src="docs/assets/how-it-works_zh.svg" alt="链路：Mac 上的监听程序监听锁屏、息屏、开合盖和睡眠事件，通过 Bark 以静默推送发送 OFFICE_ON 或 OFFICE_OFF；iPhone 上的快捷指令自动化收到 Bark 通知后开关「电脑办公」专注模式，该模式在 iPhone 锁定时静音微信和 QQ" width="100%"></p>

整条链路分四段，每段只做一件事：

| 环节 | 位置 | 作用 |
| :-- | :-- | :-- |
| `office-focus-listener` | Mac，登录启动项 | 等 macOS 通知锁屏/解锁、显示器息屏/亮屏、开盖/合盖、系统睡眠等事件，判断你是否在用电脑，发送 `OFFICE_ON` 或 `OFFICE_OFF` |
| Bark | Bark 服务器和 iPhone App | 把这个词以 `passive` 推送送到 iPhone：不响铃、不亮屏 |
| 两条快捷指令自动化 | iPhone | “收到包含 `OFFICE_ON` 的 Bark 通知就打开专注模式”，`OFFICE_OFF` 同理 |
| 名为 **电脑办公** 的专注模式 | iPhone | iPhone 锁定时静音微信和 QQ，来电和其他 App 不受影响 |

监听程序不轮询：登录时向系统登记一次要关注的事件，然后一直休眠，直到 macOS 通知它状态变了。iPhone 也从不查询 Mac，只在收到推送时才动作。

## 什么时候开，什么时候关

只有一条规则：**Mac 开着盖、亮着屏、已解锁，手机才处于「电脑办公」。**

<p align="center"><img src="docs/assets/timeline_zh.svg" alt="时间线：解锁，20 秒后手机进入电脑办公；锁屏，10 秒后恢复正常提醒；再次解锁，20 秒后进入电脑办公；合盖，立即恢复正常提醒" width="100%"></p>

| Mac 上发生什么 | iPhone 怎么变 |
| :-- | :-- |
| 开盖后停在锁屏界面 | 不变，等你解锁 |
| 解锁后连续使用满 20 秒 | 开启「电脑办公」。不到 20 秒就锁屏或合盖，则什么也不发 |
| 锁屏，或屏幕熄灭 | 10 秒后关闭「电脑办公」。这 10 秒内回来，手机不变 |
| 合盖，或 Mac 即将睡眠 | 立即关闭，赶在 Mac 断网之前发出 |
| 登录时盖子合着或屏幕锁着，或监听程序被停止 | 主动发一次 `OFFICE_OFF`，确保手机不会被误留在静音状态 |

为什么是这几个数：

- **开启前等 20 秒**：过滤掉“开盖看一眼就走”，避免手机来回切换。
- **关闭前等 10 秒**：容忍误锁屏，或屏幕刚暗下去又点亮。
- **合盖不等待**：因为 Mac 可能马上就睡了。实测合盖后约 0.66 秒，Bark 就确认收到了推送。

这些等待都是一次性计时器，不是循环倒数：锁屏会取消待发的开启，解锁会取消待发的关闭。

## 运行要求

- **Mac：** Apple 芯片的 macOS，装有 Xcode 命令行工具（`xcode-select --install`）。日常运行在 macOS 27.2.1 上。
- **iPhone：** 快捷指令 App 要有 **「通知」** 自动化触发器（作者的 iPhone 在 iOS 27 上有），并安装免费的 [Bark](https://apps.apple.com/cn/app/id1403753865)。
- 两台设备都要联网。Mac 通过 Bark 的公共服务器 `api.day.app` 发送推送。

## 配置步骤

先配好 iPhone 并手动测通，再装 Mac 上的监听程序。

### 1. 在 iPhone 上创建专注模式

**设置 → 专注模式 → ＋ → 自定**，命名为 **电脑办公**（名字随意，第 2 步里用同一个名字即可）。

| 设置项 | 怎么选 | 原因 |
| :-- | :-- | :-- |
| App | **静音下列通知**，只添加 **微信** 和 **QQ**；关闭 **即时通知** | 只让这两个 App 安静 |
| 联系人 | **静音下列通知**，名单留空；允许来电选 **所有人** | 普通电话照常响铃 |
| 选项 | 关闭 **在锁屏上显示**；如果有 **将通知静音**，选 **锁定时** | 手机放在桌上时保持黑屏；拿起来解锁后，消息照常弹出 |

被静音的消息照常到达，留在通知中心里。以 App 通知形式提醒的微信、QQ 语音通话可能也会被静音，建议实际打一次测试。

### 2. iPhone 端：Bark 与两条自动化

**安装 Bark，拿到 key。** 安装 Bark，打开后允许通知。Bark 首页会显示一个测试地址，形如 `https://api.day.app/AbCdEf123456/…`，`api.day.app/` 后面那一段就是你的 **设备 key**。它相当于密码：拿到它的人都能给你的手机发推送。一旦泄露，在 Bark 里重置即可。

**隐藏开关用的推送。** 在 **设置 → 通知 → Bark** 里，保留 **允许通知**，取消勾选 **通知中心**，保留 **锁定屏幕** 和 **横幅**。这样 `passive` 推送不会留下任何痕迹；以后用 `level=active` 或 `level=critical` 发的普通提醒仍会显示。这样设置后，下面的自动化照常生效，已实测。

**添加两条自动化。** 在 **快捷指令 → 自动化 → ＋** 里选 **「通知」** 触发器：

| 自动化 | 触发条件 | 动作 |
| :-- | :-- | :-- |
| 开始办公 | App 选 **Bark**，**信息包含** `OFFICE_ON` | **设定专注模式** → 电脑办公 → **打开** → 直到关闭 |
| 结束办公 | App 选 **Bark**，**信息包含** `OFFICE_OFF` | **设定专注模式** → 电脑办公 → **关闭** |

两条都选 **立即运行**（关闭“运行前确认”），并关掉“运行时通知”。“标题包含”“副标题包含”都留空，因为这个词放在推送正文里。

**从 Mac 手动测一次。** 把 iPhone 锁屏，屏幕朝上放在桌上，然后在 Mac 的终端里运行：

```sh
read -rs KEY                       # 粘贴你的 Bark key，按回车（不会显示出来）
curl -s "https://api.day.app/$KEY/OFFICE_ON?level=passive"; echo
# 等几秒：「电脑办公」应已开启，手机屏幕全程没亮
curl -s "https://api.day.app/$KEY/OFFICE_OFF?level=passive"; echo
unset KEY
```

每条命令都应返回 `"code":200`。每发一条，都在控制中心看一下专注模式的状态。两条都能在手机锁屏时完成切换，再继续下一步。

### 3. 不让 Mac 跟着切换

在 Mac 上打开 **系统设置 → 专注模式**，关闭 **在设备之间共享**。

如果开着共享，iPhone 的「电脑办公」会同步到 Mac，连 Mac 上的微信横幅也被静音，而你恰恰要在 Mac 上看消息。关掉后，iPhone 的专注模式只受 Bark 推送控制，Mac 自己的勿扰等专注模式也可以独立使用。

### 4. 在 Mac 上安装监听程序

```sh
git clone https://github.com/jerrymaxxx8/mac-presence-focus.git
cd mac-presence-focus
./install.sh
```

`install.sh` 会：

1. 用 `clang` 从 [`src/office-focus-listener.m`](src/office-focus-listener.m) 编译出 `build/office-focus-listener`，并做临时（ad hoc）签名；
2. 把它复制到 `~/Library/Application Support/OfficeFocusListener/`；
3. 请你输入一次 Bark key（输入时不显示），由监听程序自己存进登录钥匙串（服务名 `local.office-focus-listener.bark`）。key 不会写进任何文件；
4. 写入 `~/Library/LaunchAgents/local.office-focus-listener.plist` 并启动。之后每次登录自动运行，异常退出会自动重启。

重复运行只更新有变化的部分，被替换的文件会先备份。`./install.sh --reset-key` 可以换一个新 key。

更新后，macOS 可能会弹窗询问是否允许 `office-focus-listener` 使用钥匙串项目，因为重新编译的程序签名变了。选 **始终允许**；或者运行 `./install.sh --reset-key`，让新程序自己重新存一次 key。

### 5. 确认它在工作

把 Mac 锁屏再解锁，等 20 秒，看 iPhone 的专注模式。监听程序每发一次推送，都会在系统日志里记一行：

```sh
/usr/bin/log show --last 1h --style compact --predicate 'process == "office-focus-listener"' | grep OfficeFocus
```

```
… OfficeFocus ACCEPTED OFFICE_OFF HTTP=200 Bark=200 network=0
… OfficeFocus ACCEPTED OFFICE_ON HTTP=200 Bark=200 network=0
```

要写完整路径 `/usr/bin/log`：在 zsh 里单写 `log` 会调用同名的内置命令。

想观察事件和判断过程、又不想真的发送，可以不带参数在前台运行编译出的程序。这种模式下它不读 key，也不发推送，可以和已安装的监听程序同时运行：

```sh
./build/office-focus-listener
# 2026-12-11T11:38:30.570+08:00 READY lidOpen=1 displayAwake=1 unlocked=1
# 2026-12-11T11:38:30.570+08:00 ARM ON 20s
# …   DRY OFFICE_ON
```

按 Control-C 退出。

## 日常使用

什么都不用做。典型的一天是这样的：

1. **坐下解锁 Mac。** 20 秒后，iPhone 进入「电脑办公」。消息在 Mac 上弹横幅，iPhone 保持黑屏。
2. **一小时不碰键鼠，专心看论文。** 只要屏幕亮着，就什么都不变。
3. **锁屏离开**，或等屏幕自己熄灭。10 秒后，iPhone 恢复正常提醒；Mac 上的程序照常运行。
4. **合上盖子。** iPhone 立即恢复正常提醒。
5. **因为别的原因想让手机安静？** 照常在手机上手动切换专注模式即可。Mac 从不读取 iPhone 的状态，在它自己的状态变化之前，不会把你的设置改回去。

### 配合 Amphetamine 使用

监听程序完全不看 [Amphetamine](https://apps.apple.com/cn/app/id937984704)，它读的是物理盖子的传感器。所以即使 Amphetamine 让合盖的 Mac 保持唤醒、桌面也没锁，合盖照样算“离开”。重新开盖直接回到已解锁的桌面时，20 秒后「电脑办公」会再次开启。

监听程序自己不阻止睡眠，也不设定时唤醒；Mac 睡着时，它也跟着暂停。如果想让合盖的 Mac 可靠地保持唤醒，可以看 [amphetamine-guard](https://github.com/jerrymaxxx8/amphetamine-guard)。

## 发送与失败处理

- **只发最新状态。** 同一时间只有一个推送在发送。发送过程中状态反转了，会取消正在发送的推送，立即改发最新状态，不会积压一串过时的切换。
- **重试。** 遇到网络错误、HTTP 429 或 5xx 时，依次在 2、4、8、16、30 秒后重试，最多共发 6 次；等待期间网络恢复，就立即重发。全部失败后，网络恢复时会再试（每次状态变化最多 2 轮，间隔至少 15 秒），下一次锁屏、解锁、屏幕或合盖事件也会触发重发。
- **不重复发送。** 锁屏、息屏、合盖接连发生，只会发一条 `OFFICE_OFF`。
- **登录时**如果你不在电脑前，就发一次 `OFFICE_OFF`。**被停止时**（注销、运行 `uninstall.sh`），退出前会快速尝试发一次 `OFFICE_OFF`（超时 3 秒）。

## 资源占用

在 14 英寸 MacBook Pro（M5）上实测：

| 测量 | 结果 |
| :-- | :-- |
| 正常使用 2 小时 28 分钟，期间推送 7 次 | 累计 CPU 时间 0.139 秒，写盘 0 字节 |
| 静置 60 秒 | CPU 时间 2.22 毫秒 |
| 登录后运行 3 天 19 小时 | 累计 CPU 时间 1.23 秒 |
| 内存（`phys_footprint`） | 约 5.5 MiB |

没有轮询，两次事件之间进程完全空闲。以上只是监听程序本身的开销；联网推送和 iPhone 端的耗电没有单独测量。

## 隐私

- Bark key 存在登录钥匙串里，本项目不会把它写进日志或任何文件。
- 发出去的只有 `OFFICE_ON` 或 `OFFICE_OFF` 这个词：先到 Bark 服务器，再经 Apple 推送服务到你的 iPhone。
- 监听程序不读取按键、鼠标操作、屏幕内容，也不读取微信、QQ 的任何消息。
- 系统日志只记录它何时启动、何时停止，以及每次推送的结果。

## 局限

- **离开时没锁屏。** 如果盖子开着、屏幕亮着、桌面没锁，手机会一直保持安静，直到屏幕自己熄灭。这是有意的取舍：如果按“几分钟没操作”判断离开，你看论文、看视频时也会被误判。
- **依赖网络和 Bark 服务器。** 所有重试都没送达时，手机保持上一个状态，直到网络恢复或 Mac 状态再次变化。
- **不检查手机状态。** 「结束办公」那条自动化会关掉「电脑办公」，即使它是你手动打开的。
- **Mac 必须关闭专注模式共享**（第 3 步），所以 Mac 的专注模式不再跟随 iPhone。
- **Bark 服务器地址写在源码里**（`https://api.day.app/push`）。想用自建的 Bark 服务器，改这个地址后重新安装。
- **等待时间是源码里的常数**（[`src/office-focus-listener.m`](src/office-focus-listener.m) 中的 `target ? 20 : 10`），改完运行 `./install.sh` 即可。

## 卸载

```sh
./uninstall.sh               # 停止并删除监听程序，保留 Bark key
./uninstall.sh --remove-key  # 同时从钥匙串删除 key
```

停止监听程序时会发最后一条 `OFFICE_OFF`。iPhone 上的专注模式、Bark 和两条自动化需要你手动删除。

## 文件

```
src/office-focus-listener.m          监听程序（Objective-C，约 250 行）
launchd/local.office-focus-listener.plist   登录启动项模板
build.sh                             编译并签名
install.sh / uninstall.sh            安装、更新、卸载
docs/assets/                         README 用的示意图
```

## 许可证

[MIT](LICENSE)。Bark 是 Finb 的独立项目，采用 MIT 许可证。
