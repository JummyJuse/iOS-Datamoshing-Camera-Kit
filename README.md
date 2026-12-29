# iOS-Datamoshing-Camera-Kit
This is for LiveContainer.

# DatamoshKit – experimental LiveContainer camera effect
This source-only release is intended for consensual creative effects using your own camera. It does not create a virtual camera, modify iOS, record, send, or open camera streams by itself. It only processes camera frames already being used by the selected foreground guest app, and forwards them to that app. Do not use it to misrepresent identity or bypass verification.

## Build
Use a Mac with Xcode and the iPhoneOS SDK (iOS 18 or newer) and run `bash build.sh`. Alternatively create a private GitHub repo containing all files in this directory including the hidden .github directory. Enable Actions, run Build iPhone tweak, download the Datamosh-iOS-arm64 artifact, and extract the dylib. The workflow is provided but has not been run here. If the Xcode SDK compiler reports an error, send the actual build log. This is not an IPA and a ZIP is not an installable tweak.

## First experiment
In LiveContainer, use its documented Tweaks feature to add the built dylib only to your Discord guest app. Do not enable it globally. Relaunch the guest. Enter an ordinary test call with a consenting friend, turn on your camera and look for MOSH OFF near the top. Tap it to latch the effect, tap again to restore normal video. Try holding and releasing the Action Button with the camera active; iOS can route the Action Button, Camera Control, and volume down as the same primary capture event, so this cannot uniquely distinguish them. Volume up toggles as a secondary event. Hardware routing depends on system configuration and may not work in LiveContainer. If the camera or button fails, remove the tweak and relaunch. Do not use on a primary account if you are concerned about app terms or account restrictions.

If Discord works, test Instagram separately. No FaceTime support: FaceTime is not a guest app. Use a standalone camera effect and screen share instead.

## Technical scope
Uses standard AVCaptureVideoDataOutput sample-buffer delegates and the AVKit capture-event API in the guest process. No private camera-server APIs. A protected or proprietary camera pipeline may bypass the delegate, and a guest whose bundle identifier is not recognized will not load the hook. Default is off; inactive frames are passed unchanged, and the control is removed when frames stop. Supported pixel formats: BGRA and 8-bit NV12. The effect is a CPU block-motion feedback simulation of datamoshing, not actual codec I-frame corruption or a GPU shader. Hardware events and full app compatibility are unverified. Direct preview layers may display the original feed although an app's outgoing video may be affected. The native C core was tested independently on Linux only; the Objective-C adapter has not been compiled or device-tested.

Resources: https://github.com/LiveContainer/livecontainer.github.io/blob/main/docs/guides/tweaks.md

## Standalone camera test app
The standalone Datamosh Camera IPA is built from CameraTest/ and the same audited local C effect engine. It has no login, networking, audio capture, or recording code, and requests camera access only. Install the IPA with LiveContainer or another compatible sideloader. For a standalone test, leave the Datamosh tweak folder unassigned to avoid double processing. Tap MOSH to toggle, hold the primary camera capture button if iOS delivers it, and tap Flip to change cameras. Discord and FaceTime screen sharing may be used to show the foreground preview, depending on iOS restrictions; this app does not replace another app’s camera feed. No device testing yet.

## Version 2 — Motion lock
Instead of blending new camera colors into the feedback image, the engine now uses a coarse-to-fine block motion search between unmodified camera frames, and only copies pixels from the previously corrupted reference. Press MOSH before moving; the camera app primes the clean frame while the effect is off. The active image never fades back to the real camera; turn the effect off to reset it. This is motion-vector datamoshing simulation, not bitstream-level I-frame deletion. Native tests verify persistent color, no stationary drift, and translated-texture tracking. Device visual performance still needs testing.
