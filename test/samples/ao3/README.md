# AO3 answer samples

Each file is a made-up page. They look like the answers AO3 can give a
signed-in reader. The app's tests read them, so no test asks AO3.

| File | Status | What it stands for |
| --- | --- | --- |
| `success.html` | 200 | A normal bookmarks page, signed in |
| `challenge.html` | 403 | A Cloudflare check page |
| `rate_limited.html` | 429 | "Retry later" |
| `blocked.html` | 403 | A block page |
| `sign_in.html` | 200 | The sign-in page, because the session is gone |

The names, the note, the work, the tokens and the e-mail address are invented.
No file holds a real cookie, password, user name or bookmark.

The recorder in the app saves a real answer as JSON, with the same personal
parts replaced before the file is written.
