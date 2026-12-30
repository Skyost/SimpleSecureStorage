## 0.4.7

 - **FIX**(windows): Handle initialization without a namespace and validate channel arguments.

## 0.4.6

 - Update a dependency to the latest release.

## 0.4.5

 - Update a dependency to the latest release.

## 0.4.4

 - Update a dependency to the latest release.

## 0.4.3

 - **REFACTOR**(web): Added `configureForWeb` method that allows to easily create `WebInitializationOptions` only if needed.
 - **REFACTOR**(linux): communicate with org.freedesktop.secrets directly over D-Bus.
 - **FIX**: Reuse the cached storage instance and share initialization between concurrent callers, while allowing retries after initialization or cache-loading failures.

## 0.4.2

 - **REFACTOR**(darwin): Migrated to SPM.

## 0.4.1

## 0.4.0

> Note: This release has breaking changes.

 - **BREAKING** **REFACTOR**(web): Now relying on `cipherlib` instead of `webcrypto`.

## 0.3.7

 - **FEAT**(darwin): Added configurable Keychain accessibility support for Darwin.

## 0.3.6

- **CHORE** : Updated a dependency to the latest release.

## 0.3.5

- **CHORE** : Updated a dependency to the latest release.

## 0.3.4

 - **FIX**(linux): Now using a JSON map to store the key/values.

## 0.3.3

- **CHORE** : Updated a dependency to the latest release.

## 0.3.2

- **CHORE**(web): Updated `sembast`. ([acb08e3a](https://github.com/Skyost/SimpleSecureStorage/commit/acb08e3a0fb2a3bc359643142fb297d4e61a1fa1))

## 0.3.0

> Note: This release has breaking changes.

 - **BREAKING** **FEAT**(window): Now directly reading values from the keystore on Windows. ([13847002](https://github.com/Skyost/SimpleSecureStorage/commit/13847002bd7a4561e4484326b520a646ea473125))

## 0.2.0

 - **FIX**(darwin): Fixed some bugs on Darwin platforms. ([5802b9fa](https://github.com/Skyost/SimpleSecureStorage/commit/5802b9fa043c2891c494534170a6d72ea5d63888))
 - **FIX**: Now correctly exporting `InitializationOptions`. ([27aae024](https://github.com/Skyost/SimpleSecureStorage/commit/27aae0247381d0ba8b6e2c18db946d75d8111695))

## 0.1.1

- **FEAT**(linux): Now directly reading values from the keyring. ([cfc67ae7](https://github.com/Skyost/SimpleSecureStorage/commit/cfc67ae736846f674ac4dc1551356b2fba788789))

## 0.1.0

 - **FIRST PUBLIC RELEASE**.
