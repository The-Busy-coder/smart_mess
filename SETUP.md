# Smart Mess: Firebase setup, step by step

## 0. Install the tools (once)
- Flutter SDK (https://docs.flutter.dev/get-started/install)
- Node.js 20 (https://nodejs.org)
- Firebase CLI: `npm install -g firebase-tools`, then `firebase login`
- FlutterFire CLI: `dart pub global activate flutterfire_cli`

## 1. Create the Firebase project
1. Go to https://console.firebase.google.com > **Add project** > name it (e.g. smart-mess). Google Analytics is optional.
2. Note the **Project ID** shown under Project settings.

## 2. Upgrade to the Blaze plan
Cloud Functions and the email extension need it. Console > bottom-left **Upgrade** > Blaze.
Then open Google Cloud Billing > **Budgets & alerts** and set a small budget (e.g. $5) with an alert. Usage at mess scale normally stays inside the free quota.

## 3. Enable Authentication
Console > **Build > Authentication > Get started > Sign-in method > Email/Password > Enable**.

## 4. Create the Firestore database
Console > **Build > Firestore Database > Create database** > choose a nearby location (for India, `asia-south1` Mumbai) > **Production mode**. The security rules are deployed in step 9.

## 5. Prepare the Flutter project
```
unzip smart_mess.zip -d smart_mess && cd smart_mess
flutter create . --project-name smart_mess
flutter pub get
```

## 6. Connect the app to Firebase
```
firebase use --add        # pick your project, give it the alias "default"
flutterfire configure     # pick the same project and your platforms (Android/iOS/web)
```
This generates `lib/firebase_options.dart`, which the app imports.

## 7. Install the Cloud Functions dependencies
```
cd functions && npm install && cd ..
```

## 8. Install the email extension (sends the approval emails)
```
firebase ext:install firebase/firestore-send-email
```
(or Console > **Build > Extensions** > *Trigger Email from Firestore*). Answer the prompts:
- Email documents collection: `mail`
- SMTP connection URI: e.g. `smtps://USER:APP_PASSWORD@smtp.gmail.com:465` for a Gmail sender, or your SendGrid/Mailgun/college SMTP details. For Gmail, enable 2-step verification and create an **App Password**; never use your real password.
- Default FROM address: the sender address (use a dedicated mailbox, e.g. smartmess@yourcollege.edu.in)
- Firestore location: same as step 4

## 9. Add the one-time settings document
Console > Firestore > **Start collection** > Collection ID `config` > Document ID `settings` > fields:
| Field | Type | Example |
|---|---|---|
| `collegeDomain` | string | `yourcollege.edu.in` (no @) |
| `authorityEmail` | string | `registrar@yourcollege.edu.in` |

## 10. Deploy the functions and rules
```
firebase deploy --only functions,firestore:rules
```
First deploy can take several minutes and may ask you to enable Google Cloud APIs; accept.

## 11. Run the app
```
flutter run
```

## 12. Test every path
1. **Student:** sign up with a college email > open the verification link in the inbox > "I've verified" > enter name and roll number. You should land on the student dashboard.
2. **Admin:** sign up with a non-college email > verify > enter name. You should see "Awaiting approval", and the authority's inbox should get an email.
3. Open the link from that email > **Approve**. The waiting screen should switch to the Admin app without a restart.
4. **Resend:** on the waiting screen tap **Resend request**. A new email arrives and the old link stops working. A second tap within an hour is refused.
5. **Reject:** repeat step 2 with another email and press Reject; that user sees "Access denied".

## 13. Add sample data
- Menu: collection `menu`, document ID `2026-10-01` (today's date, yyyy-MM-dd), fields `breakfast`, `lunch`, `dinner` (strings).
- Meals are written by the Raspberry Pi (see step 14). For a quick test, add a document to `meals` with: `studentId` (a student's uid), `meal` ("lunch"), `wastePct` (number), `category` ("low"), `date` (timestamp).

## 14. Connect the Raspberry Pi
1. Console > Project settings > **Service accounts > Generate new private key**. Copy the JSON to the Pi and keep it private; it bypasses all security rules.
2. On the Pi: `pip install firebase-admin`
3. Write each result like this:
```python
import firebase_admin
from firebase_admin import credentials, firestore
from datetime import datetime, timezone
firebase_admin.initialize_app(credentials.Certificate("serviceAccount.json"))
db = firestore.client()
db.collection("meals").add({
    "studentId": "<uid of the recognised student>", "meal": "lunch",
    "wastePct": 12, "category": "low", "date": datetime.now(timezone.utc)})
```
The Pi needs a mapping from its face-recognition ID to the student's Firebase uid (for example a `rollNo` lookup in the `users` collection).

## Troubleshooting
| Symptom | Likely cause and fix |
|---|---|
| `permission-denied` in the app | Rules not deployed, or email not verified. Re-run step 10 and tap "I've verified". |
| "Admin approval is not configured yet." | `config/settings` is missing or has no `authorityEmail` (step 9). |
| No approval email | Look at the newest document in the `mail` collection: its `delivery` field shows the SMTP error. Check the extension's SMTP URI and the spam folder. |
| Deploy fails with a billing error | Blaze plan not active (step 2). |
| The review link says "not valid" | Already decided, older than 7 days, or replaced by a resend. Use Resend request. |
| Nothing happens after `claimRole` | `firebase functions:log` shows the server error. |
