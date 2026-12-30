# Change Log

All notable changes to this project will be documented in this file.
See [Conventional Commits](https://conventionalcommits.org) for commit guidelines.

## 2026-12-30

### Changes

---

Packages with breaking changes:

 - There are no breaking changes in this release.

Packages with other changes:

 - [`simple_secure_storage` - `v0.4.7`](#simple_secure_storage---v047)
 - [`simple_secure_storage_windows` - `v0.3.5`](#simple_secure_storage_windows---v035)

---

#### `simple_secure_storage` - `v0.4.7`

 - **FIX**(windows): Handle initialization without a namespace and validate channel arguments.

#### `simple_secure_storage_windows` - `v0.3.5`

 - **FIX**(windows): Handle initialization without a namespace and validate channel arguments.


## 2026-12-14

### Changes

---

Packages with breaking changes:

 - There are no breaking changes in this release.

Packages with other changes:

 - [`simple_secure_storage_android` - `v0.3.4`](#simple_secure_storage_android---v034)
 - [`simple_secure_storage_darwin` - `v0.2.5`](#simple_secure_storage_darwin---v025)
 - [`simple_secure_storage_web` - `v0.3.2`](#simple_secure_storage_web---v032)
 - [`simple_secure_storage_windows` - `v0.3.4`](#simple_secure_storage_windows---v034)
 - [`simple_secure_storage` - `v0.4.6`](#simple_secure_storage---v046)

Packages with dependency updates only:

> Packages listed below depend on other packages in this workspace that have had changes. Their versions have been incremented to bump the minimum dependency versions of the packages they depend upon in this project.

 - `simple_secure_storage` - `v0.4.6`

---

#### `simple_secure_storage_android` - `v0.3.4`

 - **FIX**: Declare `implements` at the plugin level in platform pubspecs.

#### `simple_secure_storage_darwin` - `v0.2.5`

 - **FIX**: Declare `implements` at the plugin level in platform pubspecs.

#### `simple_secure_storage_web` - `v0.3.2`

 - **FIX**: Declare `implements` at the plugin level in platform pubspecs.

#### `simple_secure_storage_windows` - `v0.3.4`

 - **FIX**: Declare `implements` at the plugin level in platform pubspecs.


## 2026-11-28

### Changes

---

Packages with breaking changes:

 - There are no breaking changes in this release.

Packages with other changes:

 - [`simple_secure_storage_linux` - `v0.2.8`](#simple_secure_storage_linux---v028)
 - [`simple_secure_storage` - `v0.4.5`](#simple_secure_storage---v045)

Packages with dependency updates only:

> Packages listed below depend on other packages in this workspace that have had changes. Their versions have been incremented to bump the minimum dependency versions of the packages they depend upon in this project.

 - `simple_secure_storage` - `v0.4.5`

---

#### `simple_secure_storage_linux` - `v0.2.8`

 - **FIX**(linux): Fixed the Secret portal and the Secret Service migration in Flatpak sandboxes.


## 2026-11-28

### Changes

---

Packages with breaking changes:

 - There are no breaking changes in this release.

Packages with other changes:

 - [`simple_secure_storage_android` - `v0.3.3`](#simple_secure_storage_android---v033)
 - [`simple_secure_storage_linux` - `v0.2.7`](#simple_secure_storage_linux---v027)
 - [`simple_secure_storage` - `v0.4.4`](#simple_secure_storage---v044)

Packages with dependency updates only:

> Packages listed below depend on other packages in this workspace that have had changes. Their versions have been incremented to bump the minimum dependency versions of the packages they depend upon in this project.

 - `simple_secure_storage` - `v0.4.4`

---

#### `simple_secure_storage_android` - `v0.3.3`

 - **FEAT**: support AGP 9.

#### `simple_secure_storage_linux` - `v0.2.7`

 - **FIX**(linux): Used the libsecret keyring file in Flatpak and Snap sandboxes.


## 2026-10-14

### Changes

---

Packages with breaking changes:

 - There are no breaking changes in this release.

Packages with other changes:

 - [`simple_secure_storage` - `v0.4.3`](#simple_secure_storage---v043)
 - [`simple_secure_storage_linux` - `v0.2.6`](#simple_secure_storage_linux---v026)
 - [`simple_secure_storage_platform_interface` - `v0.2.4`](#simple_secure_storage_platform_interface---v024)
 - [`simple_secure_storage_web` - `v0.3.1`](#simple_secure_storage_web---v031)
 - [`simple_secure_storage_android` - `v0.3.2`](#simple_secure_storage_android---v032)
 - [`simple_secure_storage_darwin` - `v0.2.4`](#simple_secure_storage_darwin---v024)
 - [`simple_secure_storage_linux_libsecret` - `v0.1.1`](#simple_secure_storage_linux_libsecret---v011)
 - [`simple_secure_storage_windows` - `v0.3.3`](#simple_secure_storage_windows---v033)

Packages with dependency updates only:

> Packages listed below depend on other packages in this workspace that have had changes. Their versions have been incremented to bump the minimum dependency versions of the packages they depend upon in this project.

 - `simple_secure_storage_android` - `v0.3.2`
 - `simple_secure_storage_darwin` - `v0.2.4`
 - `simple_secure_storage_linux_libsecret` - `v0.1.1`
 - `simple_secure_storage_windows` - `v0.3.3`

---

#### `simple_secure_storage` - `v0.4.3`

 - **REFACTOR**(web): Added `configureForWeb` method that allows to easily create `WebInitializationOptions` only if needed.
 - **REFACTOR**(linux): communicate with org.freedesktop.secrets directly over D-Bus.
 - **FIX**: Reuse the cached storage instance and share initialization between concurrent callers, while allowing retries after initialization or cache-loading failures.

#### `simple_secure_storage_linux` - `v0.2.6`

 - **REFACTOR**(linux): communicate with org.freedesktop.secrets directly over D-Bus.
 - **FIX**: Correct the federated plugin declaration so applications can explicitly select an alternative Linux implementation, including the legacy libsecret fallback.

#### `simple_secure_storage_platform_interface` - `v0.2.4`

 - **REFACTOR**(platform_interface): `InitializationOptions` is now truly immutable.
 - **FIX**: Reuse the cached storage instance and share initialization between concurrent callers, while allowing retries after initialization or cache-loading failures.

#### `simple_secure_storage_web` - `v0.3.1`

 - **REFACTOR**(web): Added `configureForWeb` method that allows to easily create `WebInitializationOptions` only if needed.


## 2026-07-08

### Changes

---

Packages with breaking changes:

 - There are no breaking changes in this release.

Packages with other changes:

 - [`simple_secure_storage` - `v0.4.2`](#simple_secure_storage---v042)
 - [`simple_secure_storage_darwin` - `v0.2.3`](#simple_secure_storage_darwin---v023)

---

#### `simple_secure_storage` - `v0.4.2`

 - **REFACTOR**(darwin): Migrated to SPM.

#### `simple_secure_storage_darwin` - `v0.2.3`

 - **REFACTOR**(darwin): Migrated to SPM.


## 2026-04-17

### Changes

---

Packages with breaking changes:

 - There are no breaking changes in this release.

Packages with other changes:

 - [`simple_secure_storage` - `v0.4.1`](#simple_secure_storage---v041)

---

#### `simple_secure_storage` - `v0.4.1`


## 2026-04-17

### Changes

---

Packages with breaking changes:

 - [`simple_secure_storage` - `v0.4.0`](#simple_secure_storage---v040)
 - [`simple_secure_storage_web` - `v0.3.0`](#simple_secure_storage_web---v030)

Packages with other changes:

 - There are no other changes in this release.

---

#### `simple_secure_storage` - `v0.4.0`

 - **BREAKING** **REFACTOR**(web): Now relying on `cipherlib` instead of `webcrypto`.

#### `simple_secure_storage_web` - `v0.3.0`

 - **BREAKING** **REFACTOR**(web): Now relying on `cipherlib` instead of `webcrypto`.


## 2025-11-29

### Changes

---

Packages with breaking changes:

 - There are no breaking changes in this release.

Packages with other changes:

 - [`simple_secure_storage` - `v0.3.7`](#simple_secure_storage---v037)
 - [`simple_secure_storage_android` - `v0.3.1`](#simple_secure_storage_android---v031)
 - [`simple_secure_storage_darwin` - `v0.2.2`](#simple_secure_storage_darwin---v022)
 - [`simple_secure_storage_platform_interface` - `v0.2.3`](#simple_secure_storage_platform_interface---v023)
 - [`simple_secure_storage_linux` - `v0.2.5`](#simple_secure_storage_linux---v025)
 - [`simple_secure_storage_web` - `v0.2.3`](#simple_secure_storage_web---v023)
 - [`simple_secure_storage_windows` - `v0.3.2`](#simple_secure_storage_windows---v032)

---

#### `simple_secure_storage` - `v0.3.7`

 - **FEAT**(darwin): Added configurable Keychain accessibility support for Darwin.

#### `simple_secure_storage_android` - `v0.3.1`

 - **FIX**: prevent ANR on Android and freezes on iOS with Flutter Thread Merge (3.29+).

#### `simple_secure_storage_darwin` - `v0.2.2`

 - **REFACTOR**(ios): extract executeInBackground helper to reduce code duplication.
 - **FIX**: prevent ANR on Android and freezes on iOS with Flutter Thread Merge (3.29+).
 - **FEAT**(darwin): Added configurable Keychain accessibility support for Darwin.

#### `simple_secure_storage_platform_interface` - `v0.2.3`

 - **FEAT**(darwin): Added configurable Keychain accessibility support for Darwin.

#### `simple_secure_storage_linux` - `v0.2.5`

#### `simple_secure_storage_web` - `v0.2.3`

#### `simple_secure_storage_windows` - `v0.3.2`

 - **CHORE** : Updated a dependency to the latest release.


## 2025-11-08

### Changes

---

Packages with breaking changes:

 - There are no breaking changes in this release.

Packages with other changes:

 - [`simple_secure_storage` - `v0.3.6`](#simple_secure_storage---v036)
 - [`simple_secure_storage_android` - `v0.3.0`](#simple_secure_storage_android---v030)
 - [`simple_secure_storage_linux` - `v0.2.4`](#simple_secure_storage_linux---v024)

---

#### `simple_secure_storage` - `v0.3.6`

#### `simple_secure_storage_android` - `v0.3.0`

#### `simple_secure_storage_linux` - `v0.2.4`


## 2025-10-05

### Changes

---

Packages with breaking changes:

 - There are no breaking changes in this release.

Packages with other changes:

 - [`simple_secure_storage` - `v0.3.5`](#simple_secure_storage---v035)
 - [`simple_secure_storage_android` - `v0.2.2`](#simple_secure_storage_android---v022)
 - [`simple_secure_storage_darwin` - `v0.2.1`](#simple_secure_storage_darwin---v021)
 - [`simple_secure_storage_linux` - `v0.2.3`](#simple_secure_storage_linux---v023)
 - [`simple_secure_storage_platform_interface` - `v0.2.2`](#simple_secure_storage_platform_interface---v022)
 - [`simple_secure_storage_web` - `v0.2.2`](#simple_secure_storage_web---v022)
 - [`simple_secure_storage_windows` - `v0.3.1`](#simple_secure_storage_windows---v031)

---

#### `simple_secure_storage` - `v0.3.5`

#### `simple_secure_storage_android` - `v0.2.2`

#### `simple_secure_storage_darwin` - `v0.2.1`

#### `simple_secure_storage_linux` - `v0.2.3`

 - chore: Updated peer dependencies.

#### `simple_secure_storage_platform_interface` - `v0.2.2`

#### `simple_secure_storage_web` - `v0.2.2`

#### `simple_secure_storage_windows` - `v0.3.1`


## 2025-04-21

### Changes

---

Packages with breaking changes:

 - There are no breaking changes in this release.

Packages with other changes:

 - [`simple_secure_storage` - `v0.3.4`](#simple_secure_storage---v034)
 - [`simple_secure_storage_linux` - `v0.2.2`](#simple_secure_storage_linux---v022)

---

#### `simple_secure_storage` - `v0.3.4`

 - **FIX**(linux): Now using a JSON map to store the key/values.

#### `simple_secure_storage_linux` - `v0.2.2`

 - **FIX**(linux): Now using a JSON map to store the key/values.


## 2025-04-19

### Changes

---

Packages with breaking changes:

 - There are no breaking changes in this release.

Packages with other changes:

 - [`simple_secure_storage_linux` - `v0.2.1`](#simple_secure_storage_linux---v021)
 - [`simple_secure_storage` - `v0.3.3`](#simple_secure_storage---v033)

---

#### `simple_secure_storage_linux` - `v0.2.1`

 - **FIX**(linux): Fixed a bug with `warmupKeyring`.

#### `simple_secure_storage` - `v0.3.3`

