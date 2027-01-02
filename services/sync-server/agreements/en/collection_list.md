<!--
PomoFlow agreement source draft (review copy, NOT the authoritative online version).
- The authoritative online version = the published copy in the admin console "Agreements" page;
- Editing this file has no automatic effect; create and publish a new version in the admin console;
- Placeholders (must be filled in and republished before store submission/launch):
  [Operator Name] [ICP Filing No.] [Contact Email] [Server Location] [Effective Date];
- Do not use HTML tags, images, or external links in the body (escaped by the
  server renderer; the agreement reading page does not support them either).
-->

# PomoFlow Personal Information Collection List

Version: v1.0 (Effective date: [Effective Date])

In accordance with the Personal Information Protection Law of the People's Republic of China and relevant regulations of the Ministry of Industry and Information Technology, the list below discloses the personal information collected by PomoFlow (desktop and mobile).

## 1. General Notes

1.1 PomoFlow is a local-first application: before you register an account and enable cloud sync, all business data stays on your device and we collect no information.

1.2 The table below lists only the collection that occurs **after cloud sync is enabled**; users who do not enable cloud sync are not affected by it.

## 2. Collection List

| Scenario | Item | Type | Sensitive personal information? | Purpose | Context | Stored at | Retention |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Registration/sign-in | Username | Account information | No | Creating and identifying the account | Registration, sign-in | Sync server | While the account is active |
| Registration/sign-in | Password (argon2id one-way hash) | Account information | Yes (credential) | Identity verification | Registration, sign-in | Sync server | While the account is active |
| Registration/sign-in | Email address | Account information | Yes (contact channel) | Registration/sign-in, verification codes, password recovery, deletion confirmation | Email registration/sign-in/rebinding | Sync server | While the account is active |
| Sign-in | Device name, device identifier | Device information | No | Device session management; recognizing/signing out unknown devices | Sign-in | Sync server | While the account is active (deleted on revocation/deletion) |
| Sign-in/registration | IP address, operation time | Network logs | No (not used for precise location) | Brute-force protection, anomalous-account detection, security audits | Sign-in, registration | Sync server | 180 days, auto-deleted on expiry |
| Account profile | Nickname, short bio | Basic personal profile | No | Displaying the profile across devices | When you choose to fill them in | Sync server | While the account is active |
| Account profile | Avatar image | Basic personal profile | No | Displaying the profile across devices | When you actively upload one | Sync server | While the account is active (deleted on removal/deletion) |
| Cloud sync | Tasks (incl. subtasks), projects, tags, and completion status | Business data | No | Syncing data across devices | After cloud sync is enabled | Sync server | While the account is active (deleted on account deletion) |
| Cloud sync | Pomodoro focus records | Business data | No | Syncing data across devices | After cloud sync is enabled | Sync server | While the account is active (deleted on account deletion) |
| Cloud sync | Daily/weekly/monthly/yearly reviews | Business data | No | Syncing data across devices | After cloud sync is enabled | Sync server | While the account is active (deleted on account deletion) |
| Cloud sync | Mottos, journal, quick notes | Business data | No | Syncing data across devices | After cloud sync is enabled | Sync server | While the account is active (deleted on account deletion) |
| Check for updates | Current app version | Software information | No | Deciding whether an update is needed | When checking for updates | Local comparison only, not retained | Not retained |
| Email verification code | Email verification code (digest only) | Account information | No | Verifying the email address | Email registration/sign-in/deletion etc. | Sync server | Short-lived; expires and is deleted automatically |

## 3. Information We Do Not Collect

We do **not** collect: precise geolocation, contacts, SMS messages, call logs, clipboard contents, full photo library contents (only the single avatar image you actively pick through the system picker), installed-app lists, advertising identifiers, or sensor information; we do not perform user profiling or personalized recommendations; and we integrate no third-party analytics, advertising, or push SDKs.

## 4. Updates to This List

This list may be updated as product features change; after each update a new version will be published and you will be prompted to read it. Questions may be sent to [Contact Email].

Operator: [Operator Name] ICP filing no.: [ICP Filing No.]
