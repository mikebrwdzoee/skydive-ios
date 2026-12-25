# Skydive replay practice

Unofficial modification of JuanQuenga/skydive-ios, revision 10456012c84261a648005dc594c07bde4c5a5370. Requires iOS 27. Start in **Settings → Clash Royale practice**. The feature is off by default.

## Try a screenshot first

1. Choose an uncropped portrait screenshot from a replay on this iPhone. Pick Card 1 and tap the middle of its artwork. Repeat for the other three hand positions. Use the arrows to refine a marker by one original image pixel.
2. Place Meter left and Meter right on the horizontal center line at the ends of the entire elixir track, even when only partly full. Check the estimate against a known amount. An empty or obscured bar may read as unclear.
3. Select a card marker. Save the name, cost and role of a clearly visible portrait. Repeat with other screenshots until you have up to eight samples. Save the same name to replace a sample. Swipe to remove it. Use a fresh image to check recognition.
4. Set a focus and reserve. Defense and Pressure prefer a matching role, then a flexible card. Cycle considers cards costing up to three. The coach respects your reserve and can suggest holding. It only considers the cards you labeled and the visible meter. It cannot predict enemy moves or track the opponent's elixir.
5. Turn on the tap drill and aim for the selected marker. The orange dot shows where you tapped. The drill tracks average and best distance in image pixels for the current marker. Changing markers resets the stats. The drill never changes iOS touch coordinates.

Screenshot and recording review need no live session, API key or Soniox credits. Only markers, deck labels, color samples and preferences are saved by this feature. The original image remains in Photos.

## Review a recording without signing in

In **Settings → Clash Royale practice**, choose a portrait screen recording from Photos. Leave the live practice toggle off for local review. Use the slider to find the visible hand. Pause to label your cards or adjust the markers. Tap **Scan replay** to sample the recording every half second, or step manually with the two half-second buttons. The preview is silent. The app reads one frame at a time and removes its temporary video copy when the reader is released. Your original stays in Photos.

Card matching checks nearby positions when the center is uncertain. The meter checks adjacent strips for alignment errors. The local readout analyzes individual frames. A question mark means the card was unclear or untrained. When a card costs too much, the coach can show how much elixir to wait for or why your reserve prevents the play.

## Optional live replay review

Enable **View-only practice** before starting a session. Confirm the home screen says **Replay practice · View only**. Live sessions still require the original app's pairing, ChatGPT access, screen sharing and microphone permissions. Screen and audio are sent to OpenAI. This change does not grant access or alter billing. Keep sensitive apps closed.

Open a replay manually. The mode rejects remote phone actions throughout the session. The coach needs two distinct known portraits, a readable meter and two consistent observations. It sends short hints to the Live Activity. Expand the Dynamic Island for details. Private reply previews suppress hints. iOS can throttle updates. Stop the session and disable practice to restore normal voice control.

Faster sampling changes the moving-frame minimum interval from 125 to 80 milliseconds. Battery and data use may rise. Actual latency depends on capture, device and network performance. Image recognition is experimental. Different layouts, dimmed cards, effects and unusual colors can produce errors. Recalibrate if the display changes. Use for replay review and follow the game's fair-play rules.

## Build options

- With the separate Skydive-Practice.yml file, place that one file at .github/workflows/Skydive-Practice.yml on the default branch of a repository you control. Open Actions → Build Skydive Practice → Run workflow. The workflow fetches the pinned public source, applies these changes in the runner, verifies the resulting Git tree, tests and builds on Xcode 27. It never pushes a commit or needs your signing key. Check Actions minutes before starting. After a successful run, download and unzip the Skydive-Practice-unsigned artifact.
- With this source archive, extract on a Mac with Xcode 27 and follow the prerequisites in README.md. Run bash Scripts/build-macos.sh from the extracted folder. Output is .build/cell-use-demo-unsigned.ipa.
- The IPA requires signing for the main app and extensions with appropriate identifiers, provisioning profiles and the Network Extensions entitlement. Keep the certificate and private key on your own device. Preserve the embedded extensions. See README.md for the upstream setup details.

## Verification

Run bash Scripts/test-royale.sh for native recognition and coaching tests. On macOS this also runs Swift checks covering the command filter, note privacy, pacing and frame integration. The source package was prepared on Linux. The C tests and Python bootstrap tests ran there. Running the Swift checks, building the iOS target and checking real replay footage on device remain necessary.
