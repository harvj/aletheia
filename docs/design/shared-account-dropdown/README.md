# Library account dropdown

Actual Chromium captures from the Library Rails view on loopback, with a
disposable authenticated session and synthetic eligibility. The local preview
uses Library's built-in artwork fallback. The application endpoint was held
for 650 ms and then allowed to respond. A subsequent failed refresh left the
still-valid entries and open menu intact.

- [Desktop](library-switcher-1440.png)
- [Mobile](library-switcher-390.png)
- [Timing observations](timing.jsonl)

## Live icons and the Auth entry

Chromium captures of the signed-in Library page rendered by Rails and served
on loopback, with synthetic eligibility for an Auth administrator. Icons came
from a verified copy of the published Site Art assets. Library has one color
appearance, so there is no dark capture.

- [Desktop](library-menu-1440.jpg)
- [Mobile](library-menu-390.jpg)
