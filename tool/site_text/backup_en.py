"""Text for the "Backup and data security" page (backup.html), language "en". Pure data: nothing here builds HTML.
backup_ta.py and backup_hi.py hold the same keys in Tamil and Hindi; tool/build_website.py builds one page per language.

Every claim here was checked against the app (lib/backup/, lib/screens/settings/, lib/utils/password_utils.dart,
lib/services/usage_stats_service.dart) and against Google's and Microsoft's own help pages on 9 December 2026.
Keep it that way: no promise the app does not keep (backups run only while the app is open and signed in; files are not encrypted).
<n>1</n> in a text becomes a green numbered marker that matches the numbers drawn on the screenshots."""

TEXT = {
    'file': 'backup.html',
    'title': 'Backup and data security: keep a copy in Google Drive or OneDrive',
    'description': ('How Invoiceo backs up your billing data: automatic backup to your own Google Drive or OneDrive folder, '
                    'restoring on a new computer if your PC breaks, the safety checks it runs, and how your data is protected.'),
    'crumb': 'Backup and data security',
    'byline': 'By {biz} · Last updated {date}',
    'eyebrow': 'Backup and data security',
    'h1': 'If your computer breaks, a recent copy is waiting in your cloud',
    'lead': ('Invoiceo keeps your data on your own computer. Turn on automatic backup, choose a folder in Google Drive or OneDrive, '
             'and a recent copy is always waiting in your own cloud account.'),
    'flow_label': 'How a backup travels: from your computer to your backup folder, to your cloud account, and back to a new computer',
    'flow': [
        ('monitor', 'Your computer', 'Invoiceo saves your bills here'),
        ('folder', 'Your backup folder', 'In Google Drive or OneDrive'),
        ('cloud', 'Your cloud account', 'Google or Microsoft keeps a copy'),
        ('laptop', 'A new computer', 'Restore it and carry on'),
    ],
    'flow_arrows': ['a copy every day', 'uploaded by Drive', 'when you need it'],
    'jump_label': 'On this page',
    'jump': [('turn-on', 'Turn it on'), ('cloud', 'Google Drive or OneDrive'), ('restore', 'Restore'),
             ('checks', 'Safety checks'), ('security', 'Data security'), ('questions', 'Questions')],

    'on': {
        'eyebrow': 'Step by step',
        'title': 'Turn on automatic backup',
        'lead': 'Open Invoiceo as an Admin, go to <b>Settings → Backup</b> and use the <b>Automatic backup</b> card. The numbers match the picture.',
        'steps': [
            ('Turn it on', 'Switch on <b>Automatic backup</b>. From now on, a copy is saved on its own while Invoiceo is open.'),
            ('Choose how often', 'Pick <b>Every day</b> (best for a shop) or <b>Every week</b>. Under <b>Copies to keep</b>, choose 5, 10 or 30.'),
            ('Choose a cloud folder', 'Click <b>Change folder</b> and pick a folder inside Google Drive or OneDrive, for example <code>G:\\My Drive\\Invoiceo Backups</code>.'),
            ('Check the badge', 'A green <b>Google Drive</b> or <b>OneDrive</b> badge means the folder is inside Google Drive or OneDrive, so their app uploads the copies while it is running and signed in. Click <b>Back up now</b> for the first copy; the card then shows <b>Last backup: Today</b>.'),
        ],
        'note': 'Only an Admin can change these settings, and they apply to every company on this computer.',
        'alt': ('The Invoiceo Backup settings with automatic backup on: every day, 10 copies kept, a folder in Google Drive '
                'with a green Google Drive badge, and the last backup made today'),
    },

    'cloud': {
        'eyebrow': 'Where the copies go',
        'title': 'Use Google Drive or OneDrive',
        'lead': ('Invoiceo never signs in to Google or Microsoft. It saves each copy into a folder on your computer, and the '
                 'Google Drive or OneDrive app uploads that folder to your own account whenever the computer is online and their app is running.'),
        'cards': [
            {'name': 'Google Drive', 'tone': 'brand',
             'items': ['Install <b>Google Drive for desktop</b> from Google and sign in with your Google account.',
                       'Your <b>My Drive</b> appears in File Explorer, usually as drive <b>G:</b>.',
                       'Make a folder there, for example <b>Invoiceo Backups</b>, and choose it in Invoiceo.',
                       'Free space: 15 GB, shared with Gmail and Google Photos.'],
             'link': ('Google’s help for Drive for desktop', 'https://support.google.com/drive/answer/10838124')},
            {'name': 'OneDrive', 'tone': 'teal',
             'items': ['<b>OneDrive</b> comes with Windows 11 and with some versions of Windows 10. Sign in with your Microsoft account.',
                       'Your OneDrive folder is usually <b>C:\\Users\\YourName\\OneDrive</b>.',
                       'Make a folder there, for example <b>Invoiceo Backups</b>, and choose it in Invoiceo.',
                       'Free space: 5 GB.'],
             'link': ('Microsoft’s help for OneDrive on Windows',
                      'https://support.microsoft.com/en-us/onedrive/sync-your-computer-s-files-and-folders-with-onedrive')},
        ],
        'note': 'iCloud Drive and Dropbox folders work the same way, and Invoiceo shows their badge too.',
    },

    'restore': {
        'eyebrow': 'If your computer breaks',
        'title': 'Restore everything on a new computer',
        'lead': 'Your latest copy is waiting in your Google Drive or OneDrive. Four steps bring your business back.',
        'steps': [
            ('Install Invoiceo', 'Install the same or a newer version of Invoiceo on the new computer, from the <a href="download.html">Download page</a>.'),
            ('Get your latest backup', 'Sign in to Google Drive or OneDrive on the new computer, or download the newest file from drive.google.com or onedrive.com. Automatic copies are named <code>invoiceo_auto_…</code>, with the date and time.'),
            ('Restore it', 'Open Invoiceo and log in (on a new install, use the first-time login shown on the screen, click <b>Skip for now</b> when it asks for a new password, and skip the setup). Go to <b>Settings → Backup</b>, click <b>Import / restore</b>, pick the file and click <b>Confirm</b> <n>1</n>.'),
            ('Open Invoiceo again', 'Click <b>Close App Now</b> and open Invoiceo again. Your customers, products, bills, payments and settings are back, and you log in with your old username and password. Automatic backup is set on each computer and is not part of the backup, so turn it on again in <b>Settings → Backup</b> and choose your cloud folder.'),
        ],
        'notes': ['Before it replaces anything, Invoiceo saves the data already on that computer as a <b>Before restore</b> backup.',
                  'A wrong or damaged file is refused, and a backup made by a newer version asks you to update Invoiceo first.',
            'Each backup holds one company: if you have more than one, restore the first, then add each other company in <b>Settings → Companies</b>, switch to it and restore its own backup.'],
        'alt': 'Restoring a backup in Invoiceo: the Restore Backup message asks to replace all current data with the backup, with Cancel and Confirm buttons',
        'done_alt': 'The message Invoiceo shows after a restore: Restore Successful, with a Close App Now button',
    },

    'checks': {
        'eyebrow': 'Built-in safety',
        'title': 'Checks Invoiceo does for you',
        'lead': 'A backup only helps if it works on the day you need it. These checks run on their own.',
        'cards': [
            ('check-circle', 'Every copy is checked',
             'Each automatic copy is made while nothing is being saved, and checked as a real Invoiceo file. It is written under a temporary name and renamed only when it is complete, so a half-written file never shows up as a backup.'),
            ('layers', 'Keeps the last 5, 10 or 30',
             'Only older automatic copies of this company, made on this computer, are deleted. Your other files and your manual backups are never touched.'),
            ('alert', 'Warns you if a backup fails',
             'If the folder is missing or cannot be used, a red warning appears on the dashboard, with a button that opens the Backup settings.'),
            ('clock', 'Catches up after a day off',
             'If the computer was off when a copy was due, Invoiceo makes it about 20 seconds after it is next opened and signed in.'),
            ('rotate', 'Restores safely',
             'Before a restore, the current data is saved as a <b>Before restore</b> backup. If replacing the data fails partway, the old data is put back.'),
            ('copy', 'Two computers, one folder',
             'Two computers can save into the same backup folder without deleting each other’s copies. Each one still keeps its own data.'),
        ],
        'saved': {
            'title': 'Back up by hand, too',
            'text': ('<b>Create backup</b> <n>1</n> saves a copy at any moment, and <b>Import / restore</b> <n>2</n> brings one back. '
                     'Every restore first keeps a <b>Before restore</b> copy <n>3</n>. These copies stay in the app’s own folder on this computer: '
                     'open a saved backup’s menu to <b>Download</b> it (a copy goes to your Downloads folder, and from there you can copy it to a pen drive) or <b>Share</b> it.'),
            'alt': 'The Invoiceo Backup page: Create backup, Export as JSON and Import / restore buttons, and a list of saved backups that includes a Before restore copy',
        },
        'warn': {
            'title': 'You will know if something is wrong',
            'text': ('If the backup folder cannot be found, for example because Google Drive is not running or the drive letter changed, '
                     'Invoiceo says so on the dashboard. Click <b>Open Backup settings</b> <n>1</n> and choose the folder again.'),
            'alt': 'The Invoiceo dashboard with a red warning that the automatic backup failed because the folder was not found, and an Open Backup settings button',
        },
    },

    'security': {
        'eyebrow': 'Data security',
        'title': 'Your data stays yours',
        'lead': 'Invoiceo is offline software. There is no Invoiceo server holding your business data, and no online account.',
        'cards': [
            ('hard-drive', 'On your computer only',
             'Customers, products, bills and payments are stored in Invoiceo’s data folder on your computer. We never receive a copy, and the copies in your Google Drive or OneDrive are under your own account.'),
            ('lock', 'Passwords are never stored as plain text',
             'Each login password is stored only as a one-way code (a hash), never as the password itself. A new install asks you to set your own password, at least 8 characters long.'),
            ('users', 'Admin and User roles',
             'Only an Admin sees the full Settings (backup, users, company details) and can delete bills, customers or products. Staff with a User login do the daily billing.'),
            ('log-out', 'Automatic sign-out',
             'Invoiceo signs out when nobody has used it for a set time. The default is 3 days; you can choose a shorter time, down to 30 minutes, or set your own.'),
            ('key', 'Forgot your password?',
             'Ask us for a reset code through the <a href="contact.html">contact page</a>. It works only on your computer, only for your username and for about 3 days, and it is digitally signed, so a made-up code does not work.'),
            ('globe', 'What goes online',
             'Only two things: a check for a new version, about once a day, and anonymous usage counts (a random ID, the event, the app version and the system). Never customers, products, bills or amounts. You can turn the counts off in <b>Settings → Software Info</b>. <a href="privacy.html">Read the privacy policy.</a>'),
        ],
    },

    'know': {
        'title': 'Good to know',
        'items': [
            ('Backup files are not password-locked.', 'Anyone who gets a backup file can open it. Keep your Google or Microsoft account safe with a strong password and 2-step verification.'),
            ('Keep Invoiceo open on working days.', 'Automatic backup runs while Invoiceo is open and signed in. With <b>Every day</b> on, a shop that opens daily gets a copy every day.'),
            ('One company at a time.', 'Automatic backup copies the company that is open. If you have more than one company, open each one now and then.'),
            ('Leave Invoiceo’s own data folder where it is.', 'Do not move the app’s data folder into Google Drive or OneDrive. Point the backup there instead.'),
            ('Backup is not sync.', 'Each computer keeps its own data. A restore replaces the data on that computer; it does not merge bills from two computers.'),
        ],
    },

    'faq': {
        'eyebrow': 'Questions',
        'title': 'Questions about backup',
        'items': [
            ('Does Invoiceo upload my data?',
             'No. Invoiceo only saves a copy into a folder on your computer. If that folder is in Google Drive or OneDrive, their app uploads it to your own account. Invoiceo has no server that holds your business data.'),
            ('What does it cost?',
             'Automatic backup is part of the free app. Google gives 15 GB free, shared with Gmail and Google Photos, and OneDrive gives 5 GB free. If the account is full, new copies stay on your computer but are not uploaded until you make space.'),
            ('How far back can I go?',
             'Invoiceo keeps the last 5, 10 or 30 automatic copies: one a day with <b>Every day</b>. Google Drive and OneDrive also keep deleted files in their bin for 30 days.'),
            ('Can two computers share bills this way?',
             'No. A backup keeps a spare copy; it does not join two computers. Each computer has its own data. For billing on several computers, <a href="customization.html">ask us about custom work</a>.'),
            ('I never turned it on. What now?',
             'Turn it on today: it takes a minute. Until then, your data is only on your computer, so a broken disk could take it with it.'),
        ],
    },

    'cta': {
        'title': 'Turn on automatic backup today',
        'lead': 'Already using Invoiceo? Open <b>Settings → Backup</b>. New here? Download it free and set up your business in a few minutes.',
        'dl': 'Download free',
        'how': 'See how it works',
        'meta': 'Version {version} · Windows, macOS and Linux',
    },

    'howto_name': 'How to back up Invoiceo to Google Drive or OneDrive',
    'howto_desc': 'Turn on automatic backup in Invoiceo and save the copies into a Google Drive or OneDrive folder. Invoiceo makes a copy while it is open and signed in, and the Google Drive or OneDrive app uploads it to your own cloud account.',
    'full_size': 'Open full size',
}
