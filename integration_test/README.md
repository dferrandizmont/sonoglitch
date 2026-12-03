# Integration tests

Start an Android emulator, then run the integration suite from the project root:

```sh
flutter test integration_test -d <emulator>
```

For a platform-free run after resolving dependencies, use:

```sh
flutter test integration_test --no-pub -d flutter-tester --no-dds
```

This suite is separate from `flutter test`, which only discovers tests under `test/`. The permission recovery case exercises the production 20-second timeout, so a full run takes more than 20 seconds.

The app routes and controllers are real. Permissions, the camera device, and gallery saving are faked. The still image renderer is also faked (`FakeStyleController.renderStill`); the preview shaders remain real. The test checks the saved PNG signature and dimensions against the rendered still. Set the emulator language to English.

The 1.1 flows cover the three-second self-timer and its cancellation, torch and zoom through a fake camera device, a JPEG gallery import and save, and the permission-free demo. The timer test uses the app's own countdown (three seconds, plus four seconds to check cancellation); it does not wait for a 20-second timeout. The import and demo screens use their production renderers.
