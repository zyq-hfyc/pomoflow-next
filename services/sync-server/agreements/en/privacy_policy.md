<!--
PomoFlow agreement source draft (review copy, NOT the authoritative online version).
- The authoritative online version = the published copy in the admin console "Agreements" page;
- Editing this file has no automatic effect; create and publish a new version in the admin console;
- Placeholders (must be filled in and republished before store submission/launch):
  [Operator Name] [ICP Filing No.] [Contact Email] [Server Location] [Effective Date];
- Do not use HTML tags, images, or external links in the body (escaped by the
  server renderer; the agreement reading page does not support them either).
-->

# PomoFlow Privacy Policy

Version: v1.0 (Effective date: [Effective Date])

[Operator Name] ("we" or "us") fully understands the importance of personal information to you. In accordance with the Personal Information Protection Law of the People's Republic of China, the Cybersecurity Law of the People's Republic of China, and other laws and regulations, we process your personal information under the "minimum necessary" principle. Please read this policy carefully before using PomoFlow, paying particular attention to the sections you care about most.

## 1. How We Collect and Use Your Personal Information

### 1.1 Local-first: no collection by default

PomoFlow is a local-first pomodoro timer and task management application. When you use PomoFlow **without registering an account and without enabling cloud sync**:

- All of your business data (tasks, projects, tags, pomodoro focus records, reviews, journal, quick notes, notification text templates, etc.) is stored only on your own device;
- We do not collect, upload, or analyze any usage data;
- The app embeds no third-party advertising, analytics, or push SDKs.

### 1.2 Registration and sign-in

Only when you actively register an account or sign in do we collect the following information, for creating the account, verifying identity, and protecting account security:

| Item | Purpose |
| --- | --- |
| Username | Creating and identifying your account |
| Password (stored only as an argon2id one-way hash) | Verifying your identity; we cannot recover the original password |
| Email address (email registration/rebinding) | Registration and sign-in, sending verification codes, password recovery, deletion confirmation |
| Device name and device identifier | Showing signed-in devices in "Device session management" so you can recognize and sign out unknown devices |
| IP address and time at sign-in/registration | Recording sign-in logs for brute-force protection, anomalous-account detection, and security audits |

Sign-in logs are used for security purposes only and are automatically deleted after 180 days; you can also review your own sign-in history in the app at any time.

### 1.3 Account profile

You may optionally set a nickname, a short bio, and upload an avatar. This information is provided at your discretion and is used to display your profile across devices. Leaving it blank does not affect core functionality.

### 1.4 Cloud sync

Only after you register an account and enable cloud sync will the following business data be transmitted over an encrypted channel and stored on our servers, for syncing among your own devices:

- Tasks (including subtasks) and their completion status;
- Projects and tags;
- Pomodoro focus records;
- Daily/weekly/monthly/yearly reviews;
- Mottos;
- Journal and quick notes.

The detailed scope is defined in the Personal Information Collection List. Cloud sync exists solely to transfer data among your own devices; we will not use the data above for any other purpose. Personalization settings such as notification text templates are stored only locally and never synced.

### 1.5 App updates

The app provides a "check for updates" feature. Checking for updates sends a request to our self-hosted distribution service; only app version information and the download package are transferred — none of your business data or personally identifying information is included.

## 2. How We Use Cookies and Similar Technologies

The PomoFlow app clients do **not** use cookies or similar technologies for any tracking. Our web services use necessary session credentials only for sign-in sessions; they are not used for behavior analysis, and no third-party analytics scripts are embedded.

## 3. How We Share, Transfer, and Publicly Disclose Your Personal Information

3.1 **Sharing**: We do not share your personal information with any third party. The app integrates no third-party advertising, analytics, or push SDKs; see the Third-Party SDK and Shared Information List for details.

3.2 **Transfer**: We do not transfer your personal information to any third party. If a transfer occurs due to a merger or acquisition, we will require the new holder to remain bound by this policy.

3.3 **Public disclosure**: We do not publicly disclose your personal information, except as otherwise required by laws and regulations.

3.4 Your cloud sync data is stored on servers located in [Server Location].

## 4. How We Store and Protect Your Personal Information

4.1 **Retention period**: Account information and cloud sync data are retained while your account is active; sign-in logs are retained for 180 days; after you delete your account and the 15-day cooling-off period expires, your account information and cloud sync data on the server will be deleted or anonymized.

4.2 **Security measures**:

- Passwords are stored only as argon2id one-way hashes and cannot be recovered;
- Traffic between clients and the server uses encrypted channels;
- The sign-in endpoint has brute-force protection (IP-based failure limits);
- Session tokens are stored server-side only in hashed form;
- The server exposes only necessary service ports; internal management interfaces are not exposed to the public internet.

4.3 If a personal information security incident unfortunately occurs, we will promptly activate our emergency response plan as required by law and notify you through push notifications, announcements, and similar means.

## 5. How You Can Manage Your Personal Information

You have the following rights over your personal information, all exercisable directly in the app:

| Right | Where |
| --- | --- |
| View/correct profile | Account page: view and edit username, nickname, bio, avatar |
| View sign-in history | Account page: sign-in logs (time/IP/device) |
| Manage device sessions | Account page: view and sign out / revoke any device session |
| Export data | Export all of your data from within the app |
| Delete account | Start deletion on the account page; cancellable within the 15-day cooling-off period; server data is deleted after it expires |

5.2 You may disable cloud sync and stop using account-related features at any time and use the app in local-only mode (in which case we collect no information).

5.3 You may exercise the rights above or file a complaint via [Contact Email]; we will respond within 15 business days.

## 6. Protection of Minors

6.1 PomoFlow is offered to the general public; we do not market to minors. If you are a child under 14, please read this policy with a guardian and use our account services only with your guardian's consent.

6.2 If we discover that a child's personal information has been collected without prior guardian consent, we will try to delete the relevant data as soon as possible.

## 7. How This Policy Is Updated

7.1 This policy may be updated from time to time. Updated versions will be published in the management system and take effect immediately; the app will prompt you to read the latest version.

7.2 For material changes (such as changes to the scope of collection or purposes of use), we will notify you prominently and seek your consent again.

## 8. How to Contact Us

Operator: [Operator Name]
Contact email: [Contact Email]
ICP filing no.: [ICP Filing No.]

If you have any questions, comments, or complaints about this policy or the processing of personal information, contact us through the channels above; we will respond within 15 business days.
