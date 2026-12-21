# EarOff

EarOff turns off Automatic Ear Detection when your AirPods connect to your Mac. It’s for pairs that pause your music when you turn your head and keep forgetting you disabled the setting.

At login and whenever a Bluetooth device with “AirPods” in its name connects, EarOff opens the device’s page in System Settings. If the switch is on, EarOff clicks it once and checks that it turned off. Between connections you can still change it yourself.

## Install

You need the Xcode Command Line Tools and System Settings in English. Development and testing have been on Apple silicon running macOS Tahoe 26.6.2.

```sh
git clone https://github.com/4luckynikita/earoff.git
cd earoff
make install
```

Allow Bluetooth access when prompted so EarOff can detect connections. To let it operate the switch, go to **System Settings → Privacy & Security → Accessibility**. Click **+**, press **⇧⌘G** and enter `~/Applications/EarOff.app`. Add EarOff, turn it on and reconnect your AirPods.

Accessibility gives an app broad control over your Mac’s interface. You can see everything EarOff does with it in [EarOff.m](EarOff.m). If you rebuild the app, you may need to remove it from the Accessibility list and add it again.

## If the switch stays on

EarOff can miss a connection if it can’t find the AirPods page. This happened with one of the pairs used for testing. It stops trying after about 25 seconds. Quit System Settings and reconnect your AirPods to try again.

If Settings is already open, EarOff may switch away from the page you’re on. If it starts Settings in the background, it leaves it running.

## Uninstall

Run `make uninstall` in the cloned folder. This stops EarOff and removes `~/Applications/EarOff.app` and `~/Library/LaunchAgents/local.EarOff.plist`. Remove EarOff from the Accessibility list. Uninstalling leaves the ear detection switch as it is.
