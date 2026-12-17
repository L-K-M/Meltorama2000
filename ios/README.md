# Meltorama for iPhone

This native SwiftUI and UIKit target supports iOS 17 and later. It shares
the Swift project model, renderer and encoders with macOS. OpenGL ES 3
is deprecated on iOS. It runs the Android shaders directly, which keeps
the displacement field and all brush kernels identical. No third-party
runtime code is included.

## Build

Install Xcode, Python 3 and XcodeGen. From the repository root, set
`DEVICE` to the paired iPhone identifier and `DERIVED` to an absolute
build directory unique to your checkout. Set the development team and
bundle identifier in `ios/project.yml` if you use a different account.

```sh
xcrun devicectl list devices
python3 ios/generate.py
xcodebuild -project ios/Meltorama.xcodeproj -scheme Meltorama \
  -configuration Debug -destination "platform=iOS,id=$DEVICE" \
  -derivedDataPath "$DERIVED" -allowProvisioningUpdates \
  -allowProvisioningDeviceRegistration build
APP_PATH="$DERIVED/Build/Products/Debug-iphoneos/Meltorama.app"
BUNDLE_ID=ch.lkmc.meltorama.ios
xcrun devicectl device install app --device "$DEVICE" "$APP_PATH"
xcrun devicectl device info apps --device "$DEVICE" --bundle-id "$BUNDLE_ID"
xcrun devicectl device process launch --device "$DEVICE" "$BUNDLE_ID"
```

## Exercise a development build

Leave the editor first. The following check relaunches the app in a
sample session. Keep the phone unlocked. After the sample animation
exports finish, copy the test directory to a fresh local destination
and read `result.txt`. Check the home and editor screenshots, the GIF
and MP4, and the restored project. Launch normally after testing.

```sh
xcrun devicectl device process launch --device "$DEVICE" --terminate-existing "$BUNDLE_ID" --device-check
xcrun devicectl device copy from --device "$DEVICE" --domain-type appDataContainer \
  --domain-identifier "$BUNDLE_ID" --source tmp/DeviceCheck --destination "$RESULTS"
xcrun devicectl device process launch --device "$DEVICE" --terminate-existing "$BUNDLE_ID"
```

For manual checks, select a sample, drag with one finger and pinch, rotate
and pan with two. Reopen the dock with the round button. Test a Fusion
photo, capture two different GOOvie frames and scrub between them.
Try Save to Photos and Share, including cancelling. Background the app,
return to the shelf, reopen the project and check the edits and frames.
Test denied camera and photo-add access. Delete only your test projects.
