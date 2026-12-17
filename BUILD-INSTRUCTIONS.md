# Shield of Light — Android app

Flutter source for the Shield of Light fact-check node app
(Library + search, file-a-claim with on-device screenshot OCR,
Android Share To target, Your requests, Support/donations).

## Cloud build (GitHub Actions)
1. Create a GitHub repository and upload ALL files in this folder
   (including the hidden .github folder).
2. Open the repo's **Actions** tab — the "Build Shield of Light APK"
   workflow runs automatically on upload (or run it manually).
3. When it finishes (about 5 minutes), open the run and download the
   **shield-of-light-apk** artifact.
4. Unzip it and install `app-debug.apk` on the phone
   (allow "install from unknown sources" for the browser/files app).

## Local build
Install Flutter 3.24.5 + JDK 17, then:
`flutter pub get && flutter build apk --debug`
APK lands in `build/app/outputs/flutter-apk/app-debug.apk`.
