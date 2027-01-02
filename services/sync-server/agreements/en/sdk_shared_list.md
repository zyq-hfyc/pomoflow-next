<!--
PomoFlow agreement source draft (review copy, NOT the authoritative online version).
- The authoritative online version = the published copy in the admin console "Agreements" page;
- Editing this file has no automatic effect; create and publish a new version in the admin console;
- Placeholders (must be filled in and republished before store submission/launch):
  [Operator Name] [ICP Filing No.] [Contact Email] [Server Location] [Effective Date];
- Do not use HTML tags, images, or external links in the body (escaped by the
  server renderer; the agreement reading page does not support them either).
-->

# PomoFlow Third-Party SDK and Shared Information List

Version: v1.0 (Effective date: [Effective Date])

As required by applicable regulations, this list discloses the third-party components integrated in PomoFlow and their personal information processing.

## 1. General Statement

1.1 PomoFlow integrates **no third-party advertising, analytics, push, or social sharing SDKs**; no third-party SDK collects personal information.

1.2 The open-source technical components in the app (such as the app framework, local database, and local notification library) all run **on the device locally** and transmit no personal information to any third party.

## 2. Channels That Transmit Personal Information Outward

| Channel | Trigger | Content transmitted | Recipient | Notes |
| --- | --- | --- | --- | --- |
| Cloud sync service | After you register an account and enable cloud sync | Account information and synced business data (scope in the Personal Information Collection List) | Our own sync server | Used solely for syncing among your own devices; never forwarded to any third party |
| Check for updates / app download | When you actively check for updates or download a new version | App version information, installation package | Our own distribution server | Carries no business data or personally identifying information |

Outside the channels above, which are triggered by you, PomoFlow does not share your personal information with any third party.

## 3. Open-Source Components Running Locally on the Device (No Personal Information Transmitted)

The components below run only on your device locally and are listed to explain their purpose:

| Component purpose | Notes |
| --- | --- |
| Local task database | Local storage of tasks, reviews, and other business data |
| Background scheduling | Offline auto-sync scheduling and local scheduling of task reminders; triggered on this device only and transmits no data itself |
| Local notifications | System notifications for pomodoro end, break end, and task reminders |
| QR code generation | Invitation QR code on the "recommend to a friend" page, generated on-device |
| System share sheet | Invokes the system share capability; sharing is triggered by you |
| Image picking | Uses the system image picker for avatar upload; reads only the single image you select |
| In-app update installation | After download completes, invokes the system installer to install the new version |

## 4. Updates to This List

This list may be updated as the product iterates; after each update a new version will be published and you will be prompted to read it. Questions may be sent to [Contact Email].

Operator: [Operator Name] ICP filing no.: [ICP Filing No.]
