# MealMirror

MealMirror is a SwiftUI app for iPhone and iPad that helps people with Type 1 diabetes review carbohydrates in the meals they choose. Start with a photo, check the food names, and record amounts from a package label or another source you trust. Pixel Kitchen uses a spinning food orbit on launch and a full-width place setting on Welcome, with the original pot and plainly labeled actions.

## Welcome

<p>
  <img src="docs/screenshots/welcome-light.png" width="260" alt="MealMirror Welcome in light mode, with the pot on an illustrated place setting and clearly labeled photo and practice actions">
  <img src="docs/screenshots/welcome-dark.png" width="260" alt="MealMirror Welcome in dark mode with the same layout and actions">
</p>

The iPhone 17 Pro Max Simulator captures show the Welcome screen after the opening animation.

## Try MealMirror

Open [`MealMirror.swiftpm`](MealMirror.swiftpm) in Xcode 27.2 and run it on an iPhone or iPad simulator. The app’s minimum deployment target is iOS 17.

1. Choose **Take a photo** or **Choose from Photos**. Use up to three views of the same meal. From Home, you can also choose **Describe a meal** or try a bundled **Practice** example.
2. Check the suggested names and correct anything you can identify. You can add a separate nutrition-label photo or work from a label alone. OCR can show text for you to read. Check the carbohydrate grams and serving yourself before entering an amount.
3. Review the amounts and their sources, then choose whether to save. History keeps the review on the device and leaves out photos and scanned label text. Use **Resume meal** on Home to return to an unfinished review during the same session.

## What the app can tell you

Photo suggestions are tentative. A picture cannot establish hidden ingredients, portion sizes, carbohydrate grams, or how much insulin to take. Practice values illustrate how to review a meal. MealMirror gives no insulin doses or treatment recommendations.

MealMirror is designed for local use without an account or a developer server. The optional Apple Intelligence image path requires iOS 27, eligible hardware, a ready on-device model, and a supported language. You can also describe a meal and enter checked amounts yourself. Photos stored only in iCloud may need to download before you can use them offline.

## Testing status

- **1.0 (41)** is available to the existing internal TestFlight group. It includes the first Pixel Kitchen interface preview.
- **1.0 (42)** adds the restored spin and a fuller Welcome screen. Xcode built it for the iPhone Simulator. The combined photo-and-label engine passed four development cases on the Mac with outbound network access blocked for the test process. Full iPhone testing, offline camera use, and broader accessibility and translation review remain open.
- MealMirror is in development for the Swift Student Challenge. It has no public app release or clinical validation.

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
