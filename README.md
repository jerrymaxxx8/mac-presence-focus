<div align="center">

# mac-presence-focus

**While you are at your Mac, your iPhone keeps WeChat and QQ quiet. When you lock the screen, close the lid or walk away, it alerts you again.**

A small macOS listener that switches an iPhone Focus through Bark and a Shortcuts automation.

[![macOS](https://img.shields.io/badge/macOS-Apple%20silicon-1f2328?logo=apple&logoColor=white)](#requirements)
[![iPhone Shortcuts](https://img.shields.io/badge/iPhone-Shortcuts%20%2B%20Bark-0969da?logo=apple&logoColor=white)](#2-iphone-setup)
[![Objective-C](https://img.shields.io/badge/Objective--C-native-438eff)](src/office-focus-listener.m)
[![License: MIT](https://img.shields.io/badge/license-MIT-2da44e)](LICENSE)

**English** · [简体中文](README_zh.md)

[The idea](#the-idea) · [How it works](#how-it-works) · [Rules](#when-the-focus-turns-on-and-off) · [Setup](#setup) · [Daily use](#daily-use) · [Limitations](#limitations)

</div>

> [!NOTE]
> This project is not affiliated with Apple, Bark or Tencent. It uses the free [Bark](https://github.com/Finb/Bark) app and server to deliver a silent push. It never reads your messages.

## The idea

At the Mac you read and answer WeChat and QQ on the Mac. Meanwhile the iPhone on the desk keeps lighting up for the same messages, which is distracting and drains its battery.

Muting the iPhone by hand works until you forget to undo it and miss messages after you leave. This project makes the switch automatic:

- **At the Mac:** the iPhone receives WeChat and QQ messages without lighting up or sounding while it is locked. Calls and all other apps behave as usual.
- **Away from the Mac:** the iPhone alerts you normally again.

## How it works

<p align="center"><img src="docs/assets/how-it-works.svg" alt="The Mac listener watches lock, display, lid and sleep events and sends OFFICE_ON or OFFICE_OFF through Bark as a silent push. A Shortcuts automation on the iPhone sees the Bark notification and turns the Computer Work Focus on or off; that Focus silences WeChat and QQ while the iPhone is locked" width="100%"></p>

The chain has four parts. Each one does a single job.

| Part | Where | What it does |
| :-- | :-- | :-- |
| `office-focus-listener` | Mac, LaunchAgent | Waits for macOS to report lock, unlock, display sleep or wake, lid open or close, and system sleep. Decides whether you are at the Mac and sends `OFFICE_ON` or `OFFICE_OFF` |
| Bark | Bark's server and iPhone app | Delivers that word to the iPhone as a `passive` push: no sound, no screen wake |
| Two Shortcuts automations | iPhone | "When a Bark notification contains `OFFICE_ON`, turn the Focus on", and the same for `OFFICE_OFF` |
| A Focus named **Computer Work** | iPhone | Silences WeChat and QQ while the iPhone is locked. Calls and other apps are untouched |

The listener does not poll. It registers for the system events once at login and sleeps until macOS reports a change. The iPhone never checks the Mac either: it reacts only when a push arrives.

## When the Focus turns on and off

There is one rule: **Computer Work is on only while the lid is open, the display is on and the Mac is unlocked.**

<p align="center"><img src="docs/assets/timeline.svg" alt="Timeline: unlock, after 20 seconds the iPhone switches to Computer Work; lock the screen, after 10 seconds it returns to normal alerts; unlock again, 20 seconds later Computer Work; close the lid, normal alerts at once" width="100%"></p>

| On the Mac | On the iPhone |
| :-- | :-- |
| Open the lid and stay at the lock screen | Nothing changes until you unlock |
| Unlock and keep using the Mac for 20 seconds | Computer Work turns on. If you lock or close the lid before that, nothing is sent |
| Lock the screen, or the display turns off | Computer Work turns off 10 seconds later. Come back within those 10 seconds and nothing changes |
| Close the lid, or the Mac starts to sleep | Computer Work turns off at once, before the Mac loses its network connection |
| Log in while the lid is closed or the screen is locked, or stop the listener | It sends `OFFICE_OFF` so that the iPhone never stays muted by mistake |

Why these numbers:

- **20 seconds before ON** filters out quick looks at the Mac, so the iPhone does not switch back and forth.
- **10 seconds before OFF** forgives an accidental lock or a display that dims and comes back.
- **No wait on lid close** because the Mac may be asleep a moment later. In testing, Bark confirmed the push about 0.66 seconds after the lid closed.

The delays are one-shot timers, not countdown loops. A lock event cancels a pending ON; an unlock cancels a pending OFF.

## Requirements

- **Mac:** macOS on Apple silicon with the Xcode command-line tools (`xcode-select --install`). In daily use on macOS 27.2.1.
- **iPhone:** the Shortcuts app with the **Notification** automation trigger, which the author's iPhone has on iOS 27, and the free [Bark](https://apps.apple.com/app/id1403753865) app.
- Both devices online. The Mac sends the push through Bark's public server, `api.day.app`.

## Setup

Set up the iPhone first and test it by hand, then install the Mac listener.

### 1. Create the Focus on the iPhone

**Settings → Focus → + → Custom**, and name it **Computer Work** (any name works; use the same one in step 2).

| Setting | Choose | Why |
| :-- | :-- | :-- |
| Apps | **Silence notifications from**: add **WeChat** and **QQ** only. Turn off **Time Sensitive** notifications | Only these two apps go quiet |
| People | **Silence notifications from** with an empty list; allow calls from **Everyone** | Phone calls keep ringing |
| Options | Turn off **Show on Lock Screen**. If it offers when to silence notifications, choose **while iPhone is locked** | The phone stays dark on the desk, but when you pick it up and unlock it, messages appear as usual |

Silenced messages still arrive and wait in Notification Center. WeChat and QQ voice calls that arrive as app notifications may be silenced too, so test one call.

### 2. iPhone setup

**Install Bark and get your key.** Install Bark, open it and allow notifications. Bark shows a test URL such as `https://api.day.app/AbCdEf123456/…`. The part after `api.day.app/` is your **device key**. Treat it like a password: anyone with it can send pushes to your phone. If it leaks, reset it in Bark.

**Hide the control pushes.** In **Settings → Notifications → Bark**, keep **Allow Notifications** on and turn off **Notification Center**, keeping **Lock Screen** and **Banners**. `passive` pushes then leave no trace at all, while pushes you send later with `level=active` or `level=critical` still show up. The automations below keep working with this setting; this was tested.

**Add the two automations.** In **Shortcuts → Automation → +**, choose the **Notification** trigger:

| Automation | Trigger | Action |
| :-- | :-- | :-- |
| Start | App **Bark**, message contains `OFFICE_ON` | **Set Focus** → Computer Work → **On** → until turned off |
| End | App **Bark**, message contains `OFFICE_OFF` | **Set Focus** → Computer Work → **Off** |

For both, choose **Run Immediately** (no confirmation) and turn off the notification shown when it runs. Leave the title and subtitle conditions empty; the word is in the message body.

**Test from the Mac.** Lock the iPhone and leave it face up, then in Terminal on the Mac:

```sh
read -rs KEY                       # paste your Bark key, then press Return
curl -s "https://api.day.app/$KEY/OFFICE_ON?level=passive"; echo
# wait a few seconds: Computer Work should now be on, and the screen should have stayed dark
curl -s "https://api.day.app/$KEY/OFFICE_OFF?level=passive"; echo
unset KEY
```

Each command should print `"code":200`. Check the Focus in Control Center after each one. Only continue when both switch while the iPhone is locked.

### 3. Keep the Focus off the Mac

On the Mac, open **System Settings → Focus** and turn off **Share across devices**.

With sharing on, the iPhone's Computer Work would also switch on the Mac and silence WeChat on the Mac, which is exactly where you want to see it. With sharing off, the iPhone Focus is controlled only by the Bark pushes, and the Mac's own Focus modes, such as Do Not Disturb, stay independent.

### 4. Install the listener on the Mac

```sh
git clone https://github.com/jerrymaxxx8/mac-presence-focus.git
cd mac-presence-focus
./install.sh
```

`install.sh`:

1. builds `build/office-focus-listener` from [`src/office-focus-listener.m`](src/office-focus-listener.m) with `clang` and signs it ad hoc;
2. copies it to `~/Library/Application Support/OfficeFocusListener/`;
3. asks for your Bark key once, without echoing it, and lets the listener store it in the login keychain (service `local.office-focus-listener.bark`). The key is not written to any file;
4. writes `~/Library/LaunchAgents/local.office-focus-listener.plist` and starts it. It runs at every login and is restarted if it crashes.

Running it again updates what changed and backs up any file it replaces. `./install.sh --reset-key` stores a new key.

After an update, macOS may ask once whether `office-focus-listener` may use the keychain item, because a rebuilt binary has a new ad hoc signature. Choose **Always Allow**, or run `./install.sh --reset-key` so the new build stores the key itself.

### 5. Check that it works

Lock the Mac and unlock it again, wait 20 seconds, and look at the iPhone's Focus. The listener writes one line per push to the system log:

```sh
/usr/bin/log show --last 1h --style compact --predicate 'process == "office-focus-listener"' | grep OfficeFocus
```

```
… OfficeFocus ACCEPTED OFFICE_OFF HTTP=200 Bark=200 network=0
… OfficeFocus ACCEPTED OFFICE_ON HTTP=200 Bark=200 network=0
```

Use the full path `/usr/bin/log`: in zsh, `log` alone is a built-in command.

To watch the events and decisions without sending anything, run the build in the foreground with no arguments. In this mode it reads no key and sends no push, so it can run next to the installed listener:

```sh
./build/office-focus-listener
# 2026-12-11T11:38:30.570+08:00 READY lidOpen=1 displayAwake=1 unlocked=1
# 2026-12-11T11:38:30.570+08:00 ARM ON 20s
# …   DRY OFFICE_ON
```

Press Control-C to stop it.

## Daily use

You do not need to do anything. A typical day:

1. **Sit down and unlock the Mac.** 20 seconds later the iPhone enters Computer Work. Messages reach the Mac as banners; the iPhone stays dark.
2. **Read for an hour without touching the keyboard.** Nothing changes as long as the display stays on.
3. **Lock the screen and leave**, or let the display turn off. 10 seconds later the iPhone alerts you normally. Programs on the Mac keep running.
4. **Close the lid.** The iPhone returns to normal alerts at once.
5. **Need the iPhone quiet for another reason?** Change its Focus by hand as usual. The Mac never reads the iPhone's state and does not switch it back until its own state changes.

### With Amphetamine

The listener does not look at [Amphetamine](https://apps.apple.com/app/id937984704) at all. It reads the physical lid sensor, so a closed lid counts as "away" even when Amphetamine keeps the Mac awake with the screen unlocked. When you open the lid and land on the unlocked desktop, Computer Work turns on again after 20 seconds.

The listener itself never prevents sleep and sets no wake timers. When the Mac sleeps, it sleeps too. For keeping a closed-lid Mac awake reliably, see [amphetamine-guard](https://github.com/jerrymaxxx8/amphetamine-guard).

## Delivery and failures

- **Latest state only.** Only one push is in flight at a time. If the state flips while a push is being sent, that push is cancelled and the newest state goes out at once, so you never get a backlog of stale switches.
- **Retries.** On a network error, HTTP 429 or a 5xx response it retries after 2, 4, 8, 16 and 30 seconds, six attempts in all. If the network comes back during the wait, it retries at once. After the last attempt it tries again when the network comes back (at most twice per state change, at least 15 seconds apart) or at the next lock, unlock, display or lid event.
- **No duplicate pushes.** Locking, display sleep and lid close in a row produce one `OFFICE_OFF`.
- **At login** it sends `OFFICE_OFF` if you are not at the Mac. **When stopped** (logout, `uninstall.sh`) it makes one quick attempt (3-second timeout) to send `OFFICE_OFF` before exiting.

## Resource use

Measured on a 14-inch MacBook Pro (M5):

| Measurement | Result |
| :-- | :-- |
| 2 h 28 min of normal use with 7 pushes | 0.139 s of CPU time in total, 0 bytes written to disk |
| 60 s idle | 2.22 ms of CPU time |
| 3 days 19 hours since login | 1.23 s of CPU time in total |
| Memory (`phys_footprint`) | about 5.5 MiB |

There is no polling: between events the process is idle. These figures are for the listener alone; the energy for the network pushes and on the iPhone was not measured separately.

## Privacy

- The Bark key lives in the login keychain and is never logged or written to disk by this project.
- The only data sent is the word `OFFICE_ON` or `OFFICE_OFF`, to Bark's server and then through Apple's push service to your iPhone.
- The listener does not read keystrokes, mouse activity, screen contents, or any message from WeChat or QQ.
- The system log records only when it started or stopped and the result of each push.

## Limitations

- **Walking away from an unlocked Mac.** If the lid stays open, the display stays on and the Mac stays unlocked, the iPhone stays quiet until the display turns off. This is deliberate: "no input for a few minutes" would also fire while you read or watch a video.
- **It needs the network and Bark's server.** If every attempt fails, the iPhone keeps its last state until the network comes back or the Mac's state changes again.
- **The iPhone is not checked.** The `OFFICE_OFF` automation turns Computer Work off even if you had turned it on by hand.
- **Focus sharing must stay off on the Mac** (step 3), so the Mac's Focus no longer follows the iPhone.
- **Bark's server is fixed** in the source (`https://api.day.app/push`). To use a self-hosted Bark server, change that URL and reinstall.
- **The delays are constants** in [`src/office-focus-listener.m`](src/office-focus-listener.m) (`target ? 20 : 10`). Change them and run `./install.sh`.

## Uninstall

```sh
./uninstall.sh               # stop and remove the listener, keep the Bark key
./uninstall.sh --remove-key  # also delete the key from the keychain
```

Stopping the listener sends a final `OFFICE_OFF`. The iPhone Focus, the Bark app and the two automations are left for you to remove by hand.

## Files

```
src/office-focus-listener.m          the listener (Objective-C, about 250 lines)
launchd/local.office-focus-listener.plist   LaunchAgent template
build.sh                             compile and sign
install.sh / uninstall.sh            install, update, remove
docs/assets/                         diagrams for this README
```

## License

[MIT](LICENSE). Bark is a separate project by Finb under the MIT license.
