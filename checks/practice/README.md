# Practice and food pin checks

From the repository root on macOS with Xcode, Swift 6 and Python 3 installed, run

```sh
bash checks/practice/run.sh
```

The first executable checks that photo names stay separate from carb amounts, edits require fresh confirmation and stored evidence is consistent. The second runs the practice and pin checks. Both executables use temporary directories. Practice preferences use a disposable suite.

| Area | Checks |
| --- | ---: |
| Practice points, optional storage, serving examples | 37 |
| Prepared markers, toggles, undo | 85 |
| Personal pins, cross-photo duplicates and limits, name-only review | 33 |
| **Total in the second executable** | **155** |

To inspect the extracted Swift input without compiling or running either executable, use

```sh
bash checks/practice/run.sh --prepare-only
```

The Python runner reads the app sources and inserts selected types and action bodies into the host template. It prints SHA-256 digests and stops if required source anchors are missing. If those declarations change, review the extraction boundaries and update the tests with them.

The host substitutes ordinary properties for SwiftUI state and records callbacks. It uses synthetic inputs. Device checks are still needed for the camera, picker, layout, VoiceOver and real navigation. This suite does not measure photo recognition accuracy.
