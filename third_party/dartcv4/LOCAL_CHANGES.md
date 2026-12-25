# Local copy of dartcv4 2.3.3

Source: https://pub.dev/packages/dartcv4 (Apache-2.0, see LICENSE).
The `example`, `test`, `tool` and `images` folders were left out.

One change, in `lib/src/hook_helpers/run_build.dart`: the native build returns
early unless the target is Windows. Only the Windows camera page uses OpenCV,
and the package has no option to skip a single platform.

To update: copy the new version here, then add that one line again.
