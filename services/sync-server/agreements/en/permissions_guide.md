<!--
PomoFlow agreement source draft (review copy, NOT the authoritative online version).
- The authoritative online version = the published copy in the admin console "Agreements" page;
- Editing this file has no automatic effect; create and publish a new version in the admin console;
- Placeholders (must be filled in and republished before store submission/launch):
  [Operator Name] [ICP Filing No.] [Contact Email] [Server Location] [Effective Date];
- Do not use HTML tags, images, or external links in the body (escaped by the
  server renderer; the agreement reading page does not support them either).
-->

# PomoFlow Permissions Usage Guide

Version: v1.0 (Effective date: [Effective Date])

To keep the app's features working, the PomoFlow mobile app (Android) requests the following system permissions only when necessary. Every permission can be denied or turned off in system settings; denying a permission does not affect local use of the app's core features — only the corresponding specific feature.

## 1. Android Permission List

| Permission | Name | When requested | Purpose | Effect of denial |
| --- | --- | --- | --- | --- |
| Network | INTERNET | Granted at install (normal permission) | Communicating with your configured sync server (cloud sync, account, update check) | Cloud sync, account, and update features unavailable; local features unaffected |
| Notifications | POST_NOTIFICATIONS | On demand when you first use the timer / after consenting to the privacy policy | System notifications for pomodoro end, break end, and task reminders | Notification reminders no longer appear; the timer works normally |
| Photos & media (read selected image) | Via the system image picker | When you actively change your avatar | Getting the single image you select as your avatar | Avatar cannot be changed; all other features work |
| Install apps | REQUEST_INSTALL_PACKAGES | When an in-app update finishes downloading and launches installation | Launching the system installer to install the update package | In-app updates unavailable; updates can still be installed manually via a package downloaded from the website |

## 2. Permission Usage Principles

2.1 Minimum necessary: only permissions essential to the corresponding feature are requested; unrelated permissions (location, contacts, SMS, call logs, etc.) are never requested.

2.2 On-demand requests: a permission triggers the system authorization dialog only when the corresponding feature is first used, not all at once at startup (notifications excepted; their request also comes only after you consent to the privacy policy).

2.3 Revocable at any time: you can manage or revoke any permission at any time in system "Settings → Apps → PomoFlow → Permissions".

## 3. iOS and Other Platforms

The iOS version is still in planning; the permissions for that platform will be added to this document when it launches.

## 4. Contact Us

Questions about permission usage may be sent to [Contact Email].

Operator: [Operator Name] ICP filing no.: [ICP Filing No.]
