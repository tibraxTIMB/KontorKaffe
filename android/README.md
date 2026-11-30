# KontorKaffe Barista – Android 3.3

The APK embeds the barista interface and native printing, encrypted local card archive and order notification support. The separate web admin at https://kontorkaffe.github.io/admin/ updates independently. Customers do not need the APK.

## Permanent APK signing (one-time local setup)

The earlier debug builds used potentially ephemeral keys. Android will only accept an in-place update with a compatible signing certificate. **Do not uninstall the existing app or clear its data to fix a signing error.** The encrypted local card archive may be lost. Preserve the original current card-sheet PDF privately before any migration; do not regenerate membership cards or reset the database.

On a trusted computer with GitHub CLI, Java keytool and Android SDK apksigner, retrieve the signing keystore used for the installed APK, and the matching original APK. Run PowerShell from this directory:

```powershell
gh auth login
.\setup-signing.ps1 -Keystore "C:\private\kontorkaffe.keystore" -Alias "kontorkaffe" -ExistingApk "C:\private\installed-version.apk" -ApkSigner "C:\Android\Sdk\build-tools\35.0.0\apksigner.bat"
```

Adjust the paths and actual alias. The script compares certificate digests before setting the four encrypted GitHub Actions secrets and dispatching the signed release workflow. Passwords are entered locally. Never commit the keystore or share it in chat. Keep an independent secure backup.

If the original signing key is irretrievable, a new permanent signing identity cannot update the old debug APK in place. After explicitly planning a migration and safeguarding local data, create a dedicated key outside the repository using interactive keytool, then use the script's explicit -NewSigningIdentity option. Do not remove the existing installation until the migration is agreed and data is secured.

Workflow: https://github.com/tibraxTIMB/KontorKaffe/actions/workflows/signed-apk.yml
Release location: https://github.com/tibraxTIMB/KontorKaffe/releases
Test builds are not signed production releases.
