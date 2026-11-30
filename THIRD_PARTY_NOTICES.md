# Third-Party Notices

SociaSava's own code is licensed under the [MIT License](LICENSE).

The app bundles the components below, which `scripts/bootstrap.sh` downloads into `Vendor/`. They aren't stored in this repository. Each one keeps its own license, and anyone who distributes a built copy of the app must follow those licenses for the parts they cover.

| Component | Used for | License |
|---|---|---|
| [CPython](https://www.python.org/) (via [BeeWare Python-Apple-support](https://github.com/beeware/Python-Apple-support)) | Embedded Python runtime | [PSF License](https://docs.python.org/3/license.html) (plus OpenSSL, libFFI, BZip2, XZ, mpdecimal) |
| [yt-dlp](https://github.com/yt-dlp/yt-dlp) | Finding video streams | [Unlicense](https://github.com/yt-dlp/yt-dlp/blob/master/LICENSE) |
| [gallery-dl](https://github.com/mikf/gallery-dl) | Photo posts and carousels | [GPL-2.0-only](https://github.com/mikf/gallery-dl/blob/master/LICENSE) |
| [requests](https://github.com/psf/requests) | HTTP for gallery-dl | Apache-2.0 |
| [urllib3](https://github.com/urllib3/urllib3) | HTTP for requests | MIT |
| [idna](https://github.com/kjd/idna) | Internationalised domain names | BSD-3-Clause |
| [charset-normalizer](https://github.com/jawah/charset_normalizer) | Text encoding detection | MIT |
| [certifi](https://github.com/certifi/python-certifi) | Trusted root certificates | MPL-2.0 |

**About gallery-dl:** it's licensed GPL-2.0-only. If you distribute a build of the app, you must also make gallery-dl's source available under its license. This repository and gallery-dl's own repository already do that. SociaSava's MIT-licensed code is compatible with GPL-2.0.
