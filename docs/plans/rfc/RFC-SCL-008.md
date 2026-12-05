# RFC-SCL-008 — Hybrid Licensing, SQLCipher Encryption & Windows Security Bridge

- **Status:** APPROVED (2026-12-03)
- **Scope:** `lib/core/security/*`, `windows/runner/security_bridge.{cpp,h}`, `database_encryption_migrator.dart`

## 1. Coexistent Product Identity (`sclinic`)
- Channel: `com.suezat.sclinic/native_security`
- Windows Registry: `HKCU\Software\Suezat\SClinic\State`
- Windows DPAPI entropy/description: `SClinicVault`
- License file: `%LOCALAPPDATA%\SuezatCore\sclinic.lic`
- Auto-trial pepper: `suezat:sclinic:autotrial:v1:7c3f9d12`

## 2. Offline-First & Graceful Server Fallback
- Offline 14-day auto-trial and Ed25519-signed offline `.lic` license activation work 100% standalone.
- Online activation against `activation.suezat.com/central/v1/licensing/sclinic/*` catches 404/network errors cleanly and displays localized guidance to use offline `.lic` or trial until Phase 8 generalizes the central licensing route (`licensing/{product}`).

## 3. SQLCipher Key Vault
- Generates 256-bit DB key protected via Windows DPAPI (`CryptProtectData`) / Android Keystore (`flutter_secure_storage`) and executes `PRAGMA key = "x'...'"` + `PRAGMA cipher_compatibility = 4` before any query.
