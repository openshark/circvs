# circvs

An online chariot race for 2 to 8 players, in the browser. Lock in your speed in secret, take the corners, and ram or lash anyone in your way. Race friends or bots, or run a stable through a season of up to ten races. The rules from the classic AH game have all been implemented - play "By the book" or select additional online options.  

**Play it at [circvs.openshark.com](https://circvs.openshark.com).** No sign-up needed.

circvs is in beta. Expect the odd rough edge, changes between releases, and data wipes: races, records and even players may be reset before 1.0. The [News page](https://circvs.openshark.com/news) lists what's new.

## An independent fan project

circvs is not affiliated with or endorsed by the publishers or rights holders of *Circus Maximus* or its variants. Its rules follow that game, designed by Michael Matheny, first published by Battleline in 1979 and developed by Don Greenwood for Avalon Hill's 1980 edition. Its art and code are its own. [More about where it comes from](https://circvs.openshark.com/about).

circvs started as a vibe coding side project I started in mid-December as a test of what I could do with no manually written code. Its pretty much all Claude. It's also another Swift/Vapor project that helps grow that terrific community.

## Report a problem

- **Something broke or looks wrong:** [open an issue](https://github.com/openshark/circvs/issues/new/choose). The race code and the version, at the bottom of the home page, help most.
- **Questions, ideas and chat:** [Discussions](https://github.com/openshark/circvs/discussions).
- **Security:** report it privately, as [SECURITY.md](SECURITY.md) says.
- **No GitHub account:** email [circvs@openshark.com](mailto:circvs@openshark.com).

## Run it locally

You need Swift 6, on macOS 13 or later or on Linux. There is no other setup: players and races go in a local SQLite file, and you play as a guest. (I'm primarily an IOS guy these days, thus Swift/Vapor).

```bash
swift run App serve --hostname 127.0.0.1 --port 8080
```

Then open <http://localhost:8080>. The tests run with:

```bash
swift test
```

Run them before you open a pull request, and say in it that they passed. For now GitHub runs the tests before each deploy, not on pull requests.

The server is Swift and Vapor, with the rules in their own module, `Sources/RaceEngine`. The browser side, in `Public`, is plain JavaScript modules and SVG, with no build step. The `Makefile` is set up for the maintainer's machine.

## Docs

- [Rules summary](docs/rules-summary.md) and [rulings](docs/rulings.md), where the original leaves a gap
- [Prototype plan](docs/prototype-plan.md), including [deploying](docs/prototype-plan.md#deploy-flyio), [cutting a release](docs/prototype-plan.md#releases) and the [Sign in with Apple settings](docs/prototype-plan.md#sign-in-with-apple-settings)

## Licence

Copyright © 2026 openshark.

circvs is free software under the [GNU Affero General Public License](LICENSE), version 3 or, at your option, any later version (`AGPL-3.0-or-later`). If you run a changed version for other people, you must offer them its source. It comes with no warranty.

The licence covers circvs's own code, art and text. It gives no rights in *Circus Maximus*.
