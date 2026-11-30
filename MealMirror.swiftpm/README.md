# MealMirror

MealMirror is a SwiftUI app playground for iPhone and iPad. It helps people with Type 1 diabetes check carbohydrates in the meals they choose. The Pixel Kitchen design uses a pot emblem, pixel-art kitchen icons and plainly labeled actions.

## Open and run

Open this `MealMirror.swiftpm` package in Xcode 27.2 and select an iPhone or iPad simulator. The deployment target is iOS 17 or later. The app bundles its Practice meals, fonts and instructions. It has no required account or developer server. If you want to choose a photo offline, make sure it is already on the device.

## Walk through a meal

1. On Welcome, use **Take a photo** on a device with a camera or **Choose from Photos**. **Try a practice meal** opens bundled examples. You can also start with **Describe a meal** from Home. Use up to three views of one meal and, if useful, one separate nutrition-label photo.
2. On the photo path, choose **Check food names** and correct any names you can identify. If all you have are names or a description, use **Done for now**. **Resume meal** on Home returns to the unfinished meal during the session.
3. To record carbohydrates, open **Check an amount**. You can work from a nutrition label alone. If text recognition is available, use it as a reading aid and verify it against the label. Enter the checked carbohydrate grams per serving and how many of those same servings you ate, or enter a final amount you have already checked. Review the inputs before adding the item.
4. Check the meal and open **Review before saving**. The review shows each included amount and its source. If you choose to save, History keeps the review on this device and leaves out photos, scanned label text, and names without amounts. You can reopen or delete a saved review.

Practice amounts are examples. Suggested names cannot determine hidden ingredients, servings, or carbohydrate amounts. The app gives no insulin doses or treatment recommendations.

## On-device processing

On eligible iOS 27 hardware with a ready Apple Intelligence model, supported language and required capabilities, Apple’s Foundation Models can suggest visible foods or dishes. The Vision fallback matches whole classifier labels to a small local catalog. Unsupported labels can be left unresolved, and manual review remains available. No custom food-model weights are bundled.

Label recognition can surface local text for checking. The entered serving and carbohydrate fields remain under the user’s control. Saved reviews keep checked amounts with their sources and are excluded from backup. Physical-device validation of storage protection and offline behavior remains open.

## Development and disclosure

This is source candidate 1.0 (42). Build 41 includes the first interface preview. Build 42 adds the restored spinning opening and the fuller Welcome layout. The opening plays for about 2.5 seconds on a cold launch and can be dismissed by tapping. Exact-candidate native testing, physical offline and camera checks, and broader accessibility and language review remain open. The Challenge package uses English. The multilingual internal source contains draft translations that need review by fluent speakers.

Before submission, review the exact package and confirm the published rules, eligibility, and asset rights. The applicant must review and understand the code, describe their individual contribution accurately, disclose AI assistance, and write the application answers personally. See [AI and asset disclosure](AI-AND-ASSET-DISCLOSURE.md).
