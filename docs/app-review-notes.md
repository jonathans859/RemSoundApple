# App Review notes (paste into App Store Connect → App Review Information → Notes)

Written for review finding 9 (2026-11-26): an app that needs a second device fails 2.1
("unable to verify functionality") unless the notes say how to exercise it, and an always-on
audio session under `UIBackgroundModes: audio` gets questioned under 2.5.4 unless the notes
name the background use. Keep this file in step with what the app actually does.

Fill in before pasting: `<DEMO VIDEO URL>` (a screen recording of the two-device flow; reviewers
accept one when they cannot reproduce the setup), and remove that line if there is none.

---

RemSound receives live audio from another computer or phone running RemSound, and can send
this device's microphone back. It is the iPhone and Mac companion to the free Windows app
RemSound (https://github.com/Ednunp/RemSound). It does nothing on its own: hearing audio
needs a second device.

Shortest way to see it work (about two minutes):
1. Install RemSound on two devices on the same Wi-Fi network: two iPhones, an iPhone and a
   Mac (same App Store app), or an iPhone and a Windows PC running the Windows app.
2. On both, open Send & Receive and enter the same password, e.g. "review".
3. Within a few seconds each device lists the other under Connectivity → Discovered peers.
   Tick it on both devices.
4. On one device, switch on "Send microphone". The other device plays that microphone's
   audio. Receiving is on by default.

Demo video of this flow: <DEMO VIDEO URL>

Permission prompts you will see:
- Local Network, at first launch. It is how the devices find and reach each other.
- Microphone, the first time "Send microphone" is switched on. Only then.
- Notifications, the first time the app is in the foreground while "Accept connections" is
  set to ask. Used only to ask whether to accept a device that wants to connect while the
  app is off screen.

Background audio: RemSound is a live audio receiver, so audio from a ticked device can begin
at any moment, also while the phone is locked. People use it as a remote listening link, for
example to a computer in another room. The app therefore keeps its audio session active in
the background so incoming audio plays immediately and the connection stays reachable. While
sending is on, the background mode also keeps the microphone stream to the other device
going. Receiving can be switched off in the app (Send & Receive → Receive audio) or with a
headset or lock-screen pause.

No account, no sign-in, no server of ours. Audio travels directly between the user's own
devices, encrypted with AES-256-GCM under the shared password. Nothing is collected.
