<div align="center">
   <img width="217" height="217" src="./screenshots/markdownreader_icon.png" alt="Logo">
</div>
   

<div align="center">
  <h1><b>MarkdownReader</b></h1>
  <p><i>An app launcher that runs iOS apps without actually installing them! </i></p>
</div>
<h6 align="center">

Crowdin Project: [![Crowdin](https://badges.crowdin.net/markdownreader/localized.svg)](https://crowdin.com/project/markdownreader) &nbsp;| &nbsp; Documentation:[liveconainer.github.io](https://markdownreader.github.io/docs/intro)

# MarkdownReader

- MarkdownReader is an app launcher (not emulator or hypervisor) that allows you to run iOS apps inside it.
- Allows you to install unlimited apps (3 app/10 app id free developer account limit does not apply here) with only one app & app id. You can also have multiple versions of an app installed with multiple data containers.
- (Below iOS 26) When JIT is available, codesign is entirely bypassed, no need to sign your apps before installing. Otherwise, your app will be signed with the same certificate used by MarkdownReader.

> [!CAUTION]
> **Important Notice Regarding Third-Party Builds of MarkdownReader**
>
> We have recently noticed the appearance of certain closed-source third-party builds of MarkdownReader. Please be aware that all your apps are installed within MarkdownReader, which means these third-party builds **have full access to your data, including sensitive information such as keychain items and login credentials**.
> 
> Furthermore, please note that we do not provide any support for issues of these third-party builds.


# Installation
**MarkdownReader comes with a standalone version and a version with built-in SideStore. [Please read the install guide here](https://markdownreader.github.io/docs/installation)**

If you encounter any issue please [read our FAQ here](https://markdownreader.github.io/docs/faq)

### Standalone 
<table>
<tr>
<td>
Stable
</td>
<td>
<a href="https://stikstore.app/altdirect/?url=https://github.com/MarkdownReader/MarkdownReader/releases/download/1.0/apps.json&exclude=markdownreader" target="_blank">
   <img src="https://raw.githubusercontent.com/StikStore/altdirect/refs/heads/main/assets/png/AltSource_Blue.png" alt="Add AltSource" width="200"/>
</a>
</td>
<td>
<a href="https://github.com/MarkdownReader/MarkdownReader/releases/latest/download/MarkdownReader.ipa" target="_blank">
   <img src="https://raw.githubusercontent.com/StikStore/altdirect/refs/heads/main/assets/png/Download_Blue.png" alt="Download .ipa" width="200"/>
</a>
</td>
</tr>
<tr>
<td>
Nightly
</td>
<td>
<a href="https://stikstore.app/altdirect/?url=https://github.com/MarkdownReader/MarkdownReader/releases/download/nightly/apps_nightly.json&exclude=markdownreader" target="_blank">
   <img src="https://raw.githubusercontent.com/StikStore/altdirect/refs/heads/main/assets/png/AltSource_Blue.png" alt="Add AltSource" width="200"/>
</a>
</td>
<td>
<a href="https://github.com/MarkdownReader/MarkdownReader/releases/download/nightly/MarkdownReader.ipa" target="_blank">
   <img src="https://raw.githubusercontent.com/StikStore/altdirect/refs/heads/main/assets/png/Download_Blue.png" alt="Download .ipa" width="200"/>
</a>
</td>
</tr>
</table>

### MarkdownReader+SideStore
|Stable|Nightly|
|:-:|:-:|
|<a href="https://github.com/MarkdownReader/MarkdownReader/releases/latest/download/MarkdownReader+SideStore.ipa" target="_blank"><img src="https://raw.githubusercontent.com/StikStore/altdirect/refs/heads/main/assets/png/Download_Blue.png" alt="Download .ipa" width="200" /></a>|<a href="https://github.com/MarkdownReader/MarkdownReader/releases/download/nightly/MarkdownReader+SideStore.ipa" target="_blank"><img src="https://raw.githubusercontent.com/StikStore/altdirect/refs/heads/main/assets/png/Download_Blue.png" alt="Download .ipa" width="200" /></a>|


## Requirements

- iOS/iPadOS 15+
   + Multitasking requires iOS/iPadOS 16.0+
- AltStore 2.0+ / SideStore 0.6.0+


# Features & Guides

### Installing Apps
- Open MarkdownReader, tap the plus icon in the upper right hand corner and select IPA files to install.
- Choose the app you want to open in the next launch.
- You can long-press the app to manage it.

### [Add Apps to Home Screen](https://markdownreader.github.io/docs/guides/add-to-home-screen)

### [Multiple MarkdownReaders](https://markdownreader.github.io/docs/guides/multiple-markdownreaders)
Using multiple MarkdownReaders allows you to run multiples different apps simultaneously, with *almost* seamless data transfer between the MarkdownReaders.

### [Multitasking](https://markdownreader.github.io/docs/guides/multitask)
You can now launch multiple apps simultaneously in in-app virtual windows. These windows can be resized, scaled, and even displayed using the native Picture-in-Picture (PiP) feature. On iPads, apps can run in native window mode, displaying each app in a separate system window. And if you wish, you can choose to run apps in multitasking mode by default in settings.

To use multitasking, hold its banner and tap **"Multitask"**. You can also make Multitask the default launch mode in settings.

>[!Note]
>1. To use multitasking, ensure you select **"Keep App Extensions"** when installing via SideStore/AltStore.  
>2. If you want to enable JIT for multitasked apps, you’ll need a JIT enabler that supports attaching by PID. (StikDebug)

### [JIT Support](https://markdownreader.github.io/docs/guides/jit-support)
### [Installing external tweaks](https://markdownreader.github.io/docs/guides/tweaks)
### [Multiple Containers/External Containers](https://markdownreader.github.io/docs/guides/containers-and-external-data)
### [Hiding Apps](https://markdownreader.github.io/docs/guides/lock-app)

### Fix File Picker & Local Notification
Some apps may experience issues with their file pickers or not be able to apply for notification permission in MarkdownReader. To resolve this, enable "Fix File Picker" & "Fix Local Notifications" accordingly in the app-specific settings.

### "Open In App" Support
- You can simply share a URL or a file to app simply by using iOS's native share sheet. In share sheet, select MarkdownReader, and MarkdownReader will ask you which app you'd like to open that URL/file in.
- What's more, you also can tap the link icon in the top-right corner of the "Apps" tab and input the URL. MarkdownReader will detect the appropriate app and ask if you want to launch it.

## Compatibility
Unfortunately, not all apps work in MarkdownReader, so we have a [compatibility list](https://github.com/MarkdownReader/MarkdownReader/labels/compatibility) to tell if there is apps that have issues. If they aren't on this list, then it's likely going run. However, if it doesn't work, please make an [issue](https://github.com/MarkdownReader/MarkdownReader/issues/new/choose) about it.

## Building
Open Xcode, edit `DEVELOPMENT_TEAM[config=Debug]` in `xcconfigs/Global.xcconfig` to your team id and compile.

## Project structure
### Main executable
- Core of MarkdownReader
- Contains the logic of setting up guest environment and loading guest app.
- If no app is selected, it loads MarkdownReaderSwiftUI.

### MarkdownReaderSwiftUI
- SwiftUI rewrite of MarkdownReaderUI (by @hugeBlack)
- Language file `Localizable.xcstrings` is in here for multilingual support. To help us translate MarkdownReader, please visit [our crowdin project](https://crowdin.com/project/markdownreader)

### MultitaskSupport
- Contains the implementation of multitasking feature.
- Based on [FrontBoardAppLauncher](https://github.com/khanhduytran0/FrontBoardAppLauncher)

### SideStore
- Supporting code for SideStore's app refreshing integration

### TweakLoader
- A simple tweak injector, which loads CydiaSubstrate and loads tweaks.
- Injected to every app you install in MarkdownReader.

### ZSign
- The app signer shipped with MarkdownReader.
- Originally made by [zhlynn](https://github.com/zhlynn/zsign).
- MarkdownReader uses [Feather's](https://github.com/khcrysalis/Feather) version of ZSign modified by khcrysalis.
- Changes are made to meet MarkdownReader's needs.

## How does it work?

### Patching guest executable
- Patch `__PAGEZERO` segment:
  + Change `vmaddr` to `0xFFFFC000` (`0x100000000 - 0x4000`)
  + Change `vmsize` to `0x4000`
- Change `MH_EXECUTE` to `MH_DYLIB`.
- Inject a load command to load `TweakLoader.dylib`

### Patching `@executable_path`
- Hook `dyld4::APIs::_NSGetExecutablePath`
- Call `_NSGetExecutablePath`
- Replace `config.process.mainExecutablePath`
  - Calculate address of `config.process.mainExecutablePath` using `dyld4::APIs` instance (passed as first parameter)
  - Use `builtin_vm_protect` or TPRO unlock to make it writable
  - Replace the address with one we have control of
- Put the original `dyld4::APIs::_NSGetExecutablePath` back

> Old Method
>- Call `_NSGetExecutablePath` with an invalid buffer pointer input -> SIGSEGV
>- Do some [magic stuff](https://github.com/khanhduytran0/MarkdownReader/blob/5ef1e6a/main.m#L74-L115) to overwrite the contents of executable_path.

### Patching `NSBundle.mainBundle`
- This property is overwritten with the guest app's bundle.

### Bypassing Library Validation
- JIT is optional to bypass codesigning. In runtime mode mode, all executables are signed so this does not apply.
- Derived from [Restoring Dyld Memory Loading](https://blog.xpnsec.com/restoring-dyld-memory-loading)

### dlopening the executable
- Call `dlopen` with the guest app's executable
- TweakLoader loads all tweaks in the selected folder
- Find the entry point
- Jump to the entry point
- The guest app's entry point calls `UIApplicationMain` and start up like any other iOS apps.

### Multi-Account support & Keychain Semi-Separation
[128 keychain access groups](./entitlements.xml) are created and MarkdownReader allocates them randomly to each container of the same app. So you can create 128 container with different keychain access groups.

## Limitations
- Entitlements from the guest app are not applied to the host app. This isn't a big deal since sideloaded apps requires only basic entitlements.
- App Permissions are globally applied.
- Guest app containers are not sandboxed. This means one guest app can access other guest apps' data.
- App extensions aren't supported. they cannot be registered because: MarkdownReader is sandboxed, SpringBoard doesn't know what apps are installed in MarkdownReader, and they take up App ID.
- Multitasking can be achieved by using multiple MarkdownReader and the multitasking feature. However, while we were able to fix physical keyboard input issue on iPadOS (https://github.com/MarkdownReader/MarkdownReader/issues/524), iPhone Mirroring uses different checks which still broke it (https://github.com/MarkdownReader/MarkdownReader/issues/793).
- Remote push notification will not work
- Querying custom URL schemes might not work(?)

## TODO
- Use ChOma instead of custom MachO parser

## License
[GNU Affero General Public License v3.0](https://github.com/MarkdownReader/MarkdownReader/blob/main/LICENSE)

## Credits
- [xpn's blogpost: Restoring Dyld Memory Loading](https://blog.xpnsec.com/restoring-dyld-memory-loading)
- [LinusHenze's CFastFind](https://github.com/pinauten/PatchfinderUtils/blob/master/Sources/CFastFind/CFastFind.c): [MIT license](https://github.com/pinauten/PatchfinderUtils/blob/master/LICENSE)
- [litehook](https://github.com/opa334/litehook): [MIT license](https://github.com/opa334/litehook/blob/main/LICENSE)
- @haxi0 & @m1337v for icon
- @Vishram1123 for the initial shortcut implementation.
- @hugeBlack for SwiftUI contribution
- @Staubgeborener for automatic AltStore/SideStore source updater
- @fkunn1326 for improved app hiding
- @slds1 for dynamic color feature
- @Vishram1123 for iOS 26+ JIT Script Support
- @StephenDev0 for AltStore source support
