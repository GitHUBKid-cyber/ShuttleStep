# ShuttleStep for iPhone: setup guide

This guide takes you from the code in this folder to ShuttleStep on the App Store. You don't need to write any code. Do the parts in order. Part 1 is free and lets you try the app right away.

**What you need**
- Your Apple-chip iMac (the Intel MacBook can't run the newest Xcode well).
- An iPhone for testing (optional for Part 1).
- A Google account (for Firebase).
- For the App Store: an Apple Developer Program membership, **$99 a year**. The account holder must be an adult (18 in the US), so if you're under 18 a parent or guardian enrolls and adds you to their team.

---

## Part 1: Run the app on your Mac (free, about 30 minutes)

1. On the iMac, open the **Mac App Store**, search for **Xcode**, and install it. It's large, so this takes a while. Open it once and let it install its extra parts. When it asks which platforms you want, make sure **iOS** is ticked.
2. Get the code: on the GitHub page for ShuttleStep, click **Code → Download ZIP**, then double-click the ZIP to unzip it. (Or use GitHub Desktop if you already have it.)
3. In the unzipped folder, open the `ios` folder and double-click **ShuttleStep.xcodeproj**. Xcode opens.
4. Wait while Xcode downloads the packages it needs (MediaPipe, Firebase, Google Sign-In). You'll see progress at the top of the window. This can take 5 to 10 minutes the first time.
5. At the top of Xcode, next to the ▶ (Run) button, click the device name and pick an iPhone simulator, for example **iPhone 17**.
6. Press **▶**. The first build takes a few minutes. A simulated iPhone appears with ShuttleStep on it.
7. To test with a real video, drag a badminton clip from Finder onto the simulator window. It goes into the simulator's Photos app. Then in ShuttleStep tap **Choose a video**, pick it, and tap **Analyze video**.

Sign-in is switched off until you finish Part 2. Everything else works, and results are saved on the (simulated) phone.

---

## Part 2: Turn on Google and Apple sign-in with Firebase (free, about 20 minutes)

Firebase is Google's free service for sign-in and saving data. ShuttleStep saves each person's match stats there. Videos stay on the phone, so you stay on the free plan and never need a credit card.

### 2a. Create the Firebase project
1. Go to [console.firebase.google.com](https://console.firebase.google.com) and sign in with your Google account.
2. Click **Create a project**, name it `ShuttleStep`, and click through. You can turn Google Analytics off.

### 2b. Add the iPhone app
1. On the project's home page, click the **iOS** button (or **Add app → iOS**).
2. For **Apple bundle ID**, type exactly: `io.github.githubkid-cyber.ShuttleStep`
3. For **App nickname**, type `ShuttleStep`. Leave App Store ID empty. Click **Register app**.
4. Click **Download GoogleService-Info.plist**.
5. In Finder, move that file into the `ios/ShuttleStep` folder (the same folder that has `ShuttleStepApp.swift` in it). Keep the name exactly `GoogleService-Info.plist`.
6. Skip the rest of Firebase's steps (adding the SDK and code). That's already done.

### 2c. Turn on the sign-in methods
1. In the left menu, open **Build → Authentication** (it may be called **Security → Authentication**) and click **Get started**.
2. On the **Sign-in method** tab, click **Google**, switch it on, choose your email as the support email, and **Save**.
3. Click **Add new provider → Apple**, switch it on and **Save**. You don't need to fill in the Services ID or keys for an iPhone app.

### 2d. Create the database
1. In the left menu, open **Build → Firestore Database** and click **Create database**.
2. Pick a location near you (for California, `us-west2` or `nam5`) and start in **production mode**.
3. Open the **Rules** tab, delete what's there, paste everything from the `ios/firestore.rules` file in this folder, and click **Publish**. These rules make sure each person can only see their own matches.

### 2e. Try it
Back in Xcode, press **▶** again. On the **Account** tab you'll now see **Sign in with Google**. Sign in, analyze a video, and the match appears in **Firestore Database → Data** under `users`.

Sign in with Apple only works once you're in the Apple Developer Program (Part 3) and running on a real iPhone.

---

## Part 3: Join the Apple Developer Program ($99 a year)

1. On [developer.apple.com/programs/enroll](https://developer.apple.com/programs/enroll/), enroll as an **Individual**. The Apple Account must have two-factor authentication on, and the person enrolling must be an adult. Apple may take a day or two to approve.
2. If a parent enrolls, they can add you in [App Store Connect](https://appstoreconnect.apple.com) under **Users and Access** with the **Admin** or **App Manager** role, so you can do the rest yourself.
3. In Xcode, open **Xcode → Settings → Accounts**, click **+**, and sign in with the developer Apple Account.

## Part 4: Run it on your iPhone

1. Plug your iPhone into the iMac with a cable. On the iPhone, tap **Trust**. If asked, turn on **Developer Mode** in **Settings → Privacy & Security** and restart the phone.
2. In Xcode, click **ShuttleStep** at the top of the left file list, then the **ShuttleStep** target, then the **Signing & Capabilities** tab.
3. Tick **Automatically manage signing** and choose your team under **Team**. Xcode sets up Sign in with Apple for you.
   - If Xcode says the bundle ID is taken, change it (for example add your initials at the end), and then also add an iOS app with that new bundle ID in Firebase (step 2b) and replace `GoogleService-Info.plist` with the new one.
4. At the top of Xcode, pick your iPhone instead of the simulator and press **▶**.

## Part 5: Put it on the App Store for free

1. In [App Store Connect](https://appstoreconnect.apple.com), click **Apps → + → New App**. Platform **iOS**, name **ShuttleStep** (if the name is taken, try "ShuttleStep: Badminton Footwork"), bundle ID `io.github.githubkid-cyber.ShuttleStep`, SKU `shuttlestep`.
2. In Xcode, pick **Any iOS Device (arm64)** at the top, then **Product → Archive**. When it finishes, the Organizer window opens. Click **Distribute App → App Store Connect → Distribute**.
3. After about 15 minutes the build shows up in App Store Connect under **TestFlight**. You can install it on your phone and your friends' phones through the TestFlight app to test first.
4. Fill in the App Store page in App Store Connect:
   - **Pricing and Availability:** price **Free**.
   - **Screenshots:** take them in the iPhone 17 Pro Max simulator with **⌘S** (saves to your Desktop). You need at least 3.
   - **Description, keywords, support URL:** the GitHub page of ShuttleStep works as the support URL.
   - **Privacy Policy URL:** use the link to `ios/PRIVACY.md` on GitHub.
   - **App Privacy:** say you collect **Email address**, **Name**, **User ID** and **Fitness** data (the match stats), linked to the user, used for **App Functionality**, and **not** used for tracking.
   - **Age rating:** answer the questions (all "None"); it comes out 4+.
   - **App Review notes:** "Sign-in is optional. Tap Analyze → Choose a video to try the app as a guest. Any badminton video filmed from behind the court works."
5. Pick the build under **Build**, click **Add for Review**, then **Submit**. Apple usually reviews within a day or two. Once approved, anyone can download ShuttleStep for free.

---

## When you change the app later
- Before each new upload, raise the **Build** number in Xcode (target → **General** → **Identity**), or the upload is refused.
- GitHub checks that the app still compiles every time code in `ios/` changes (see the **Actions** tab).
- The Xcode project is made from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen). If you change that file, run `xcodegen` in the `ios` folder.
