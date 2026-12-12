# MealMirror

<img src="MealMirror.swiftpm/Assets/Brand.xcassets/AppIcon.appiconset/AppIcon-iPhone-60@3x.png" alt="A steaming curry pot above two pixel Ms" width="110" align="right">

MealMirror is a SwiftUI app for iPhone and iPad that helps people with Type 1 diabetes review carbohydrates in the meals they choose. Start with a photo, check the food names, and record amounts from a package label or another source you trust.

## Start with a practice meal

Choose **Try a practice meal** and open the breakfast example. Point out a food, try **Mark all**, then undo the last change. In the one-slice exercise, read the fictional toast label, enter the carb grams and confirm. This exercise leaves personal History empty.

Practice points are optional. Finding a serving size, checking a label and comparing portions each earn five points once. You can unlock two plate designs. Every food and portion is welcome. The app never scores what you eat or your glucose. Only enable **Remember my points here** if you want to keep the skills and plate on this device.

## Review your own meal

1. Take a photo, choose one from Photos, or type a food name. You can use up to three views of the same meal.
2. Tap **Point out foods**. Tap a spot to name it, or add a name without placing a mark. You can edit a label, undo a change or leave a name without a number.
3. Read the package or another trusted source. You can attach a separate label photo for reference. Check the serving and the carbohydrate amount before you confirm it.
4. Review the foods with checked amounts. Only these items contribute to the total. Save if you want to revisit the review. Photos, pin positions and scanned text stay out of History.

## Run the project

Open [MealMirror.swiftpm](MealMirror.swiftpm) with Xcode 27.2 on a Mac and choose an iPhone or iPad simulator. The deployment target is iOS 17. No server, API key or remote Swift package is required. For a personal device, use your own development team and a unique bundle identifier. The public package omits the development team setting.

## What the app can tell you

Photo suggestions are tentative. A picture cannot establish hidden ingredients, portion sizes, carbohydrate grams, or how much insulin to take. Practice values illustrate how to review a meal. MealMirror gives no insulin doses or treatment recommendations.

MealMirror is designed for local use without an account or a developer server. The optional Apple Intelligence image path requires iOS 27, eligible hardware, a ready on-device model, and a supported language. You can also describe a meal and enter checked amounts yourself. Photos stored only in iCloud may need to download before you can use them offline.

## Local checks

Run [the practice checks](checks/practice/README.md) from the repository root with Xcode and Python 3 installed.

```sh
bash checks/practice/run.sh
python3 scripts/audit-localizations.py
```

## Testing status

**1.0 (58)** is source for review. The signed archive and iPhone and iPad walkthroughs are pending. This branch does not distribute an app. Mac host tests passed 155 checks for practice progress, markers, undo and name handling. A separate test checked amount confirmation and saved evidence. These checks do not measure recognition accuracy or establish clinical validity. The app does not include the experimental training weights.

The English Swift Student Challenge candidate is maintained separately. The developer is responsible for the individual submission and written responses. See [AI and asset disclosures](MealMirror.swiftpm/AI-AND-ASSET-DISCLOSURE.md). Older records below describe specific builds. The historical archive in the repository does not represent the current source.

## Welcome in an earlier build

<p>
  <img src="docs/screenshots/welcome-light.png" width="260" alt="Earlier Welcome in light mode on the iPhone 17 Pro Max simulator">
  <img src="docs/screenshots/welcome-dark.png" width="260" alt="Earlier Welcome in dark mode on the iPhone 17 Pro Max simulator">
</p>

## License

MealMirror’s original Swift and test code is available under the [MIT License](LICENSE). Keep the copyright and license notice with copies. The name, app icon, artwork and standalone media are outside the code license. See [asset credits and license scope](NOTICES.md) before distributing a fork.

## Project records

| Record | Purpose |
| --- | --- |
| [Readiness checklist](CHALLENGE-READINESS.md) · [Completion plan](SUBMISSION-COMPLETION-PLAN.md) | Submission requirements, verification and remaining work |
| [Apple technology briefing](APPLE-TECHNOLOGY-BRIEFING.md) · [Foundation Models evidence](research/foundation-models/README.md) | On-device APIs and development results |
| [Team workflow](TEAM-WORKFLOW.md) · [Stress-test plan](STRESS-TEST-PLAN.md) | Development roles and verification |
| [Worldwide evaluation plan](WORLDWIDE-MEAL-EVALUATION.md) · [Recognition research](research/recognition-architecture/README.md) | Recognition limits and how to evaluate them |
| [RxFood deep dive](replica/RXFOOD-DEEP-DIVE.md) · [Capability matrix](replica/rxfood-capabilities.csv) · [Fix plan](replica/fixes.md) | Research and feature comparisons |
| [CGM integration plan](CGM-INTEGRATION-PLAN.md) | Research for a separate connected product |
| [Package notes](MealMirror.swiftpm/README.md) · [AI and asset disclosure](MealMirror.swiftpm/AI-AND-ASSET-DISCLOSURE.md) | App package guidance and provenance |

Version-specific results are recorded in the [native journey archive](research/native-ui-journey/README.md), including the [build 13 photo-to-save journey](research/native-ui-journey/full-photo-save-20261025-build13.json), [build 27 label checks](research/native-ui-journey/label-fit-20261027-build27.json), [build 28 label inspection](research/native-ui-journey/label-inspection-20261027-build28.json), and [build 29 Review checks](research/native-ui-journey/review-provenance-20261028-build29.json). The [build 22 signed archive and upload record](research/visual/archive-20261027-build22.json) documents an earlier internal build.
