# Smart Mess (Flutter + Firebase) - Phase 1

Full Firebase walkthrough: see **SETUP.md**.

## Setup
1. `flutter create . --project-name smart_mess`
2. Create a Firebase project; enable Email/Password auth and Firestore. Cloud Functions need the Blaze (pay-as-you-go) plan; usage at mess scale is typically within the free quota.
3. `dart pub global activate flutterfire_cli && flutterfire configure`
4. `cd functions && npm install && cd .. && firebase deploy --only functions,firestore:rules`
5. `flutter pub get && flutter run`

## Roles (no manual per-user steps)
The `claimRole` Cloud Function assigns roles on the server after email verification:
- College email -> **student**, automatically.
- Any other email -> **pending admin request**. An email with a one-time, 7-day approval link goes to the college authority. They open it, press Approve or Reject (no app account needed), and the user's role becomes `admin` or `rejected`. The link only works once; the token is stored hashed.

### One-time setup
1. Install the Firebase extension **Trigger Email from Firestore** (it sends whatever is written to the `mail` collection; configure your SMTP details there).
2. In the console create `config/settings` with: `collegeDomain` (e.g. "yourcollege.edu.in") and `authorityEmail` (the approver's address).

## Firestore schema
- users/{uid}: name, rollNo, email, role (student | admin | pending | rejected), points, wasteMeter, streak
- meals/{id} (written by the Pi): studentId, meal, wastePct, category, date (Timestamp)
- menu/{yyyy-MM-dd}: breakfast, lunch, dinner
- optouts/{uid_date}: uid, date, meals[]
- complaints/{id}: studentId, mealId, reason, status (pending/upheld/rejected)
- config/settings: collegeDomain, authorityEmail
- adminRequests/{uid}: email, name, status, tokenHash, expiresAt (server-only)
