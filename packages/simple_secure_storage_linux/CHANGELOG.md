## 0.2.8

 - **FIX**(linux): Fixed the Secret portal and the Secret Service migration in Flatpak sandboxes.

## 0.2.7

 - **FIX**(linux): Used the libsecret keyring file in Flatpak and Snap sandboxes.

## 0.2.6

 - **REFACTOR**(linux): communicate with org.freedesktop.secrets directly over D-Bus.
 - **FIX**: Correct the federated plugin declaration so applications can explicitly select an alternative Linux implementation, including the legacy libsecret fallback.

## 0.2.5

## 0.2.4

- **CHORE** : Updated a dependency to the latest release.

## 0.2.3

- **CHORE** : Updated a dependency to the latest release.

## 0.2.2

 - **FIX**(linux): Now using a JSON map to store the key/values.

## 0.2.1

 - **FIX**(linux): Fixed a bug with `warmupKeyring`.

## 0.2.0+1

 - **CHORE** : Updated a dependency to the latest release.

## 0.2.0

- **CHORE** : Updated a dependency to the latest release.

## 0.1.1

- **FEAT**(linux): Now directly reading values from the keyring. ([cfc67ae7](https://github.com/Skyost/SimpleSecureStorage/commit/cfc67ae736846f674ac4dc1551356b2fba788789))

## 0.1.0

- **FIRST PUBLIC RELEASE**.
