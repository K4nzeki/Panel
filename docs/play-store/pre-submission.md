# Pre-submission checklist

1. Configure android/key.properties locally with the upload keystore; never commit it.
2. Verify Play App Signing and the final immutable application ID.
3. Build the Play AAB with:
   flutter build appbundle --release --flavor play --dart-define=STORE=play
4. Inspect the merged manifest and AAB permissions, ABIs, and 16 KB alignment.
5. Test fresh install, offline mode, denied notifications, downloads, Incognito,
   dark/light themes, 200% font scale, TalkBack, rotation, resize, and process
   death.
6. Test a small phone, large phone, tablet/foldable if supported, and Android
   12 through 16.
7. Review Play pre-launch results, upload to internal testing, then closed
   testing if required by the account.
8. Use staged rollout and keep the previous Play artifact ready for rollback.

Not verified in this environment: Flutter builds/tests, an Android device,
bundletool output, Play Console forms, signing, 16 KB alignment, and battery
behavior.
