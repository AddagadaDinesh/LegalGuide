# LegalGuide - Android Permanent Release Signing Setup & Multi-Computer Guide

This document explains the permanent Android release signing architecture for **LegalGuide** (`com.example.legalguide_app`), how to maintain backups, and how to configure any future development computer to produce 100% compatible APK updates.

---

## 1. Cryptographic Identity & Keystore Details

- **Keystore File Location**: `C:\Users\JAI MATA DI\.android\keystores\legalguide-release.jks`
- **Keystore Format**: `PKCS12`
- **Key Algorithm**: `RSA 4096-bit` with `SHA384withRSA`
- **Validity Period**: `10,950 days` (~30 years, valid until **October 14, 2056**)
- **Key Alias**: `legalguide_release_key`
- **Distinguished Name (DN)**: `CN=LegalGuide, OU=LegalGuide App, O=LegalGuide, L=Hyderabad, ST=Telangana, C=IN`
- **Certificate SHA-256 Fingerprint**:
  ```text
  09:7C:7A:EF:30:DE:5B:ED:6C:24:48:CB:93:83:65:26:5E:77:97:F0:80:44:F0:29:E7:D3:39:9C:90:3B:96:E5
  ```
  *(Lowercase: `097c7aef30de5bed6c2448cb938365265e7797f08044f029e7d3399c903b96e5`)*
- **Certificate SHA-1 Fingerprint**:
  ```text
  FC:20:57:16:C2:68:E9:66:B8:D4:A8:83:30:1A:66:6E:79:D8:72:3F
  ```

> [!IMPORTANT]
> This `.jks` file is the **cryptographic identity** of LegalGuide on Android. Android devices enforce that all future app updates must be signed with this exact certificate. Never delete this keystore or lose the password.

---

## 2. Secure Local Backup & Recovery Procedure

A backup of the credentials has been automatically created in your secure local directory:
- **Credentials Backup**: `C:\Users\JAI MATA DI\.android\keystores\legalguide-credentials-backup.txt`

### Dual External Backup Instructions (Recommended)
To ensure disaster recovery (e.g., computer disk failure or theft), establish two separate backups:

1. **Backup 1: Encrypted USB Drive / Offline Cold Storage**
   - Copy `legalguide-release.jks` and `legalguide-credentials-backup.txt` to an encrypted external flash drive or BitLocker drive.
   - Keep this drive in a safe physical location.
2. **Backup 2: Encrypted Cloud Password Vault (1Password, Bitwarden, KeePass, etc.)**
   - In your password vault, create a secure note named `LegalGuide Release Signing Key`.
   - Store the Key Alias, Passwords, and SHA-256 fingerprint.
   - Attach the binary `legalguide-release.jks` file to the vault entry as an attachment.

---

## 3. How to Configure Another Development Computer

When you or another team member set up a new development computer to build release APKs:

### Step 1: Install Development Tools
- Install Flutter SDK (matching `>= 3.13.0`).
- Install JDK (Java 17 or higher).
- Install Android SDK & Command Line Tools (Build Tools 36.0.0 or latest).
- Ensure `flutter`, `adb`, `keytool`, and `apksigner` are accessible in the system `PATH`.

### Step 2: Retrieve the Permanent Keystore
- Copy `legalguide-release.jks` from your secure backup to a directory outside Git, for example:
  - Windows: `C:\Users\<username>\.android\keystores\legalguide-release.jks`
  - Linux/macOS: `~/.android/keystores/legalguide-release.jks`
- **Never generate a new keystore on the new machine.** All machines must use this exact same file.

### Step 3: Create Local `key.properties`
In `legalguide_app/android/`, create a file named `key.properties` (copied from `key.properties.example`):

```properties
storeFile=C:/Users/<username>/.android/keystores/legalguide-release.jks
keyAlias=legalguide_release_key
storePassword=YOUR_ACTUAL_STORE_PASSWORD
keyPassword=YOUR_ACTUAL_KEY_PASSWORD
```
*(Use forward slashes `/` in file paths).*

### Step 4: Build Release APK
Run from `legalguide_app`:
```bash
flutter build apk --release
```

### Step 5: Verify APK Fingerprint
Verify that the output APK (`legalguide_app/build/app/outputs/flutter-apk/app-release.apk`) matches the permanent fingerprint:
```powershell
& "C:\Users\<username>\AppData\Local\Android\Sdk\build-tools\36.0.0\apksigner.bat" verify --print-certs build/app/outputs/flutter-apk/app-release.apk
```
Confirm the SHA-256 digest is:
`097c7aef30de5bed6c2448cb938365265e7797f08044f029e7d3399c903b96e5`.

---

## 4. Gradle Failsafe Architecture (`android/app/build.gradle.kts`)

The Gradle build script is guarded with an execution-phase check:
- If a developer attempts to run a release build without configuring `key.properties` or with a missing keystore, Gradle fails immediately with a clear error:
  `CRITICAL ERROR: Permanent release signing keystore is missing or not configured in android/key.properties.`
- Release builds will **never** silently fall back to debug signing.
- Debug builds (`flutter run`, `flutter build apk --debug`) continue to use the standard debug keystore for fast development.
