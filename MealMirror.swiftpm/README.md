# MealMirror

## Build 58 practice and photo review

Point out foods on personal photos or add a name without a location. Names alone do not add a carbohydrate amount. Check each amount against a label or a trusted source. Personal photos and positions stay with the open draft. Saved reviews contain checked items.

Choose Try a practice meal to mark the prepared breakfast, check a fictional one-slice label or compare a portion in a prepared meal. Practice points are optional, with five points once per skill. Every portion choice is welcome. Turn on Remember only to keep skill flags and your plate on this device. Turning off points clears those preferences. The one-slice exercise has no History entry. Prepared portion reviews can be saved separately.


MealMirror is a SwiftUI app playground for iPhone and iPad. It helps people with Type 1 diabetes check carbohydrates in the meals they choose. The Pixel Kitchen design uses a pot emblem, pixel-art kitchen icons and plainly labeled actions.

## Open and run

Open this `MealMirror.swiftpm` package in Xcode 27.2 and select an iPhone or iPad simulator. The deployment target is iOS 17 or later. The app bundles its Practice meals, fonts and instructions. It has no required account or developer server. If you want to choose a photo offline, make sure it is already on the device.

## Walk through a meal

1. On Welcome, use **Take a photo** on a device with a camera or **Choose from Photos**. **Try a practice meal** opens bundled examples. You can also start with **Describe a meal** from Home. Use up to three views of one meal and, if useful, one separate nutrition-label photo.
2. On the photo path, choose **Check food names** and correct any names you can identify. If the photo gives no names, tap **Type a food name**. Choose **Check an amount** to carry just that name into the form or **Use name** to keep the name alone. If all you have are names or a description, use **Done for now**. **Resume meal** on Home returns to the unfinished meal during the session.
3. To record carbohydrates, open **Check an amount**. You can work from a nutrition label alone. If text recognition is available, use it as a reading aid and verify it against the label. If you already checked the carbs for your portion, enter the amount and its source, then tap **Add a checked amount**. If the source gives carbs per serving, turn on **Calculate from servings**, check the preview, then add the item.
4. Start with the checked amount at the top. It covers only the foods you checked. Check the meal and open **Review before saving**. The review shows each included amount and its source. If you choose to save, History keeps the review on this device and leaves out photos, scanned label text, and names without amounts. You can reopen or delete a saved review.

Practice amounts are examples. Suggested names cannot determine hidden ingredients, servings, or carbohydrate amounts. The app gives no insulin doses or treatment recommendations.

## On-device processing

On eligible iOS 27 hardware with a ready Apple Intelligence model, supported language and required capabilities, Apple’s Foundation Models can suggest visible foods or dishes. The Vision fallback matches whole classifier labels to a small local catalog. Unsupported labels can be left unresolved, and manual review remains available. No custom food-model weights are bundled.

Label recognition can surface local text for checking. The entered serving and carbohydrate fields remain under the user’s control. Saved reviews keep checked amounts with their sources and are excluded from backup. Physical-device validation of storage protection and offline behavior remains open.

## Development and disclosure

This is source candidate 1.0 (58). The sample includes a separate made-up toast label for the amount exercise. In the one-slice exercise, the example provides the source. You enter the amount yourself and confirm it. Personal amounts still require an explicit source and confirmation. The Optional Practice shelf includes a bundled sample that uses the actual photo-name path. The sample remains an example and stays out of History. Personal meal reviews can still be saved and reopened. The slower food orbit and its progress bar lead into a decorative shutter with a locally bundled camera sound. Gold streaks meet in a star. A soft pop accompanies the logo as it springs out and lands on the plate. Taps do not shorten the 2.5-second orbit or activate the screen underneath. Reduce Motion and VoiceOver bypass the animation and sound. Both effects use ambient audio and require no camera, microphone or connection. The earlier build 53 Simulator run verified manual entry after an unavailable photo check, the fictional 8 g toast amount and the serving edit. Physical offline and camera checks and broader accessibility and language review remain open. The Challenge package uses English. The multilingual internal source contains draft translations that need review by fluent speakers.

Before submission, review the exact package and confirm the published rules, eligibility, and asset rights. The applicant must review and understand the code, describe their individual contribution accurately, disclose AI assistance, and write the application answers personally. See [AI and asset disclosure](AI-AND-ASSET-DISCLOSURE.md).

The opening uses “Camera Shutter” by roachpowder (CC0 1.0). See AI-AND-ASSET-DISCLOSURE.md for the source, edits and reason for using it.
