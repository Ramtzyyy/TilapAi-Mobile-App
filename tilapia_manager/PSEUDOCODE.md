# TILAPIA MANAGER - COMPLETE SYSTEM PSEUDOCODE

## SYSTEM OVERVIEW
```
A Flutter-based mobile application for managing tilapia fish farms with:
- User authentication (Email/Password and Google Sign-In)
- Pond management with Firebase Firestore database
- AI-powered fish scanning and analysis
- Feed cost calculation and analytics
- Harvest tracking and history
- Real-time data synchronization
```

---

## 1. APPLICATION ENTRY POINT (main.dart)

```pseudocode
FUNCTION main():
    INITIALIZE Flutter widgets binding
    
    TRY:
        INITIALIZE Firebase with platform-specific configuration
    CATCH error:
        PRINT error message to console
        LOG stack trace
    
    SET global error handler for Flutter errors
    SET custom error widget builder for UI errors
    
    RUN application with MyApp widget
END FUNCTION


CLASS MyApp:
    BUILD application:
        RETURN MaterialApp with:
            - Title: "Tilapia Manager"
            - Material3 disabled
            - Initial route: "/"
            
            DEFINE routes:
                "/" -> WrapperScreen (auth check)
                "/home" -> HomeScreen
                "/login" -> LoginScreen
                "/signup" -> SignUpScreen
                "/forgot" -> ForgotPasswordScreen
                "/scan" -> ScanScreen
                "/scan-preview" -> ScanPreviewScreen (with image path argument)
                "/analytics" -> AnalyticsScreen
                "/profile" -> ProfileScreen
                "/account-settings" -> AccountSettingsScreen
END CLASS
```

---

## 2. AUTHENTICATION WRAPPER (wrapper_screen.dart)

```pseudocode
CLASS WrapperScreen:
    
    BUILD UI:
        LISTEN to Firebase Auth state changes (stream)
        
        IF connection is waiting:
            DISPLAY loading screen with:
                - App logo (250px)
                - Circular progress indicator
        
        ELSE IF user is authenticated:
            NAVIGATE to HomeScreen
        
        ELSE:
            NAVIGATE to LoginScreen
END CLASS
```

---

## 3. USER AUTHENTICATION

### 3.1 LOGIN SCREEN (login_screen.dart)

```pseudocode
CLASS LoginScreen:
    DECLARE email controller
    DECLARE password controller
    DECLARE form key for validation
    DECLARE loading state flag
    DECLARE password visibility flag
    DECLARE GoogleSignIn instance
    DECLARE FirebaseAuth instance
    
    
    FUNCTION signIn():
        IF form is not valid:
            RETURN
        
        SET loading = TRUE
        
        TRY:
            AUTHENTICATE user with email and password using Firebase
            NAVIGATE to "/home" (replace current route)
            
        CATCH FirebaseAuthException:
            SWITCH error code:
                CASE "user-not-found":
                    message = "No user found for that email"
                CASE "wrong-password":
                    message = "Wrong password provided"
                CASE "invalid-email":
                    message = "Invalid email format"
                DEFAULT:
                    message = "Login failed. Please try again"
            
            SHOW snackbar with error message
            
        CATCH generic error:
            SHOW "Something went wrong" message
            
        FINALLY:
            SET loading = FALSE
    END FUNCTION
    
    
    FUNCTION signInWithGoogle():
        TRY:
            AUTHENTICATE with Google Sign-In
            IF user cancels:
                RETURN NULL
            
            GET Google authentication credentials
            CREATE Firebase credential from Google token
            SIGN IN to Firebase with credential
            RETURN user credential
            
        CATCH error:
            LOG error to debug console
            RETURN NULL
    END FUNCTION
    
    
    BUILD UI:
        CREATE gradient background (purple/blue theme)
        DISPLAY:
            - App logo (responsive size based on keyboard visibility)
            - "Welcome back!" title
            - "Sign in to your account" subtitle
            - Email text field with validation
            - Password text field with visibility toggle
            - "Forgot Password?" link
            - "LOGIN" button (calls signIn)
            - "OR" divider
            - Google Sign-In button
            - "Don't have an account? Sign Up" link
    END BUILD
END CLASS
```

### 3.2 SIGNUP SCREEN (signup_screen.dart)

```pseudocode
CLASS SignUpScreen:
    DECLARE name controller
    DECLARE email controller
    DECLARE password controller
    DECLARE form key
    DECLARE loading state
    
    
    FUNCTION signUp():
        IF form is not valid:
            RETURN
        
        SET loading = TRUE
        
        TRY:
            CREATE user with email and password in Firebase
            UPDATE user display name with entered name
            RELOAD user data
            NAVIGATE to "/home"
            
        CATCH FirebaseAuthException:
            SHOW error message in snackbar
            
        CATCH generic error:
            SHOW generic error message
            
        FINALLY:
            SET loading = FALSE
    END FUNCTION
    
    
    BUILD UI:
        DISPLAY:
            - App logo
            - "Create account" title
            - Full name text field with validation
            - Email text field with validation
            - Password text field (minimum 6 characters)
            - "SIGN UP" button (calls signUp)
            - "Already have an account? Login" link
    END BUILD
END CLASS
```

### 3.3 FORGOT PASSWORD SCREEN (forgot_password_screen.dart)

```pseudocode
CLASS ForgotPasswordScreen:
    DECLARE email controller
    DECLARE form key
    DECLARE loading state
    
    
    FUNCTION resetPassword():
        GET email from controller
        
        IF form is not valid:
            RETURN
        
        IF email is empty:
            SHOW "Please enter your email" message
            RETURN
        
        SET loading = TRUE
        
        TRY:
            SEND password reset email via Firebase
            SHOW "Reset password sent to [email]" message
            
        CATCH FirebaseAuthException:
            SHOW error message
            
        FINALLY:
            SET loading = FALSE
    END FUNCTION
    
    
    BUILD UI:
        DISPLAY:
            - App logo
            - "Forgot Password?" title
            - "Enter your email to reset password" instruction
            - Email text field
            - "SEND RESET LINK" button
            - "Back to Login" link
    END BUILD
END CLASS
```

---

## 4. HOME DASHBOARD (home_screen.dart)

```pseudocode
CLASS HomeScreen:
    DECLARE selected navigation index = 0
    DECLARE current user from Firebase Auth
    DECLARE fish statistics (sample data):
        - Average size: 15.2 cm
        - Growth rate: 2.3%
        - Feed stage: "Grower"
        - Stage number: "Stage 3"
        - Weekly growth: 3.2 cm
        - Fish count: 2450
    
    
    FUNCTION onNavBarTap(index):
        SET selected index = index
        
        SWITCH index:
            CASE 0: (Already on Home - do nothing)
            CASE 1: NAVIGATE to "/scan"
            CASE 2: NAVIGATE to "/analytics"
            CASE 3: NAVIGATE to "/profile"
    END FUNCTION
    
    
    BUILD UI:
        CREATE gradient header (blue theme)
        
        DISPLAY header section:
            - "Dashboard" title
            - "Welcome back, [username]!" greeting
        
        DISPLAY main content area with rounded corners:
            - Quick actions grid:
                * Scan Fish (camera icon) -> navigate to scan
                * Pond Management (water icon) -> opens pond list
                * Feed Calculator (analytics icon) -> navigate to analytics
                * View History (history icon) -> shows scans history
            
            - Fish statistics cards:
                * Average Size card (15.2 cm, +2.3% growth)
                * Current Feed Stage card (Grower - Stage 3)
                * Weekly Progress card (3.2 cm growth, 2450 fish)
            
            - Recent activity section:
                * Last scan timestamp
                * Recent updates list
                * "View All" button
        
        DISPLAY bottom navigation bar:
            - Home (selected)
            - Scan
            - Analytics
            - Profile
    END BUILD
END CLASS
```

---

## 5. FISH SCANNING SYSTEM

### 5.1 SCAN SCREEN (scan_screen.dart)

```pseudocode
CLASS ScanScreen:
    DECLARE ImagePicker instance
    DECLARE selected navigation index = 1
    
    
    FUNCTION onNavBarTap(index):
        SET selected index = index
        NAVIGATE based on index (same as HomeScreen)
    END FUNCTION
    
    
    FUNCTION startScan():
        SHOW modal bottom sheet with options:
            - "Take Photo" (camera) -> call captureImage(camera)
            - "Choose from Gallery" (gallery) -> call captureImage(gallery)
    END FUNCTION
    
    
    FUNCTION captureImage(source):
        TRY:
            PICK image from source (camera or gallery)
            SET image quality = 85%
            SET max dimensions = 1920x1080
            
            IF image was selected:
                NAVIGATE to "/scan-preview" with image path
                
        CATCH error:
            SHOW error message in snackbar
    END FUNCTION
    
    
    BUILD UI:
        DISPLAY:
            - Gradient header with "Fish Scanner" title
            - Main content area:
                * Large scan icon/animation
                * "Scan Your Fish" heading
                * Instructions text
                * Large "START SCAN" button (calls startScan)
                * Tips section:
                    - Good lighting tips
                    - Distance guidelines
                    - Angle recommendations
            - Bottom navigation bar (Scan selected)
    END BUILD
END CLASS
```

### 5.2 SCAN PREVIEW & ANALYSIS (scan_preview_screen.dart)

```pseudocode
CLASS ScanPreviewScreen:
    RECEIVE image path as parameter
    DECLARE analyzing state flag
    DECLARE show results flag
    DECLARE analysis results map
    
    
    FUNCTION initState():
        WAIT 500 milliseconds
        CALL analyzeImage()
    END FUNCTION
    
    
    FUNCTION analyzeImage():
        SET analyzing = TRUE
        
        // Simulate AI processing (replace with actual ML model)
        WAIT 3 seconds
        
        // Mock AI results - Replace with actual API call
        SET analysis results:
            - Size: 15.2 cm
            - Stage: "Grower"
            - Stage number: 3
            - Feed type: "Grower Feed"
            - Feed amount: "3-5% body weight"
            - Feed frequency: "2-3 times daily"
            - Confidence: 94.5%
            - Next stage: "Finisher"
            - Days to next stage: 14
            - Recommendations list:
                * "Fish is in optimal growth stage"
                * "Continue current feeding schedule"
                * "Monitor water quality daily"
                * "Expected to reach finisher stage in 2 weeks"
        
        SET analyzing = FALSE
        SET show results = TRUE
    END FUNCTION
    
    
    FUNCTION retakeScan():
        NAVIGATE back to scan screen
    END FUNCTION
    
    
    FUNCTION saveResults():
        // TODO: Save to Firebase Firestore
        SHOW "Scan results saved successfully!" message
        NAVIGATE to "/home" (clear navigation stack)
    END FUNCTION
    
    
    BUILD UI:
        DISPLAY on black background:
            - Header with close button
            - Image preview (full width)
            
            IF analyzing:
                SHOW:
                    - "Analyzing..." text
                    - Progress indicator
                    - "Please wait while AI processes the image"
            
            ELSE IF show results:
                SHOW results panel:
                    - Fish size with icon
                    - Growth stage badge
                    - Confidence percentage
                    - Feed recommendations card:
                        * Feed type
                        * Amount per feeding
                        * Frequency
                    - Next stage information
                    - AI recommendations list
                    - Action buttons:
                        * "RETAKE" (outlined)
                        * "SAVE RESULTS" (filled)
            
            ELSE:
                SHOW image only
    END BUILD
END CLASS
```

---

## 6. POND MANAGEMENT SYSTEM

### 6.1 POND MANAGEMENT SCREEN (pond_management_screen.dart)

```pseudocode
CLASS PondManagementScreen:
    DECLARE ponds list (from Firestore)
    DECLARE loading state
    
    
    FUNCTION initState():
        CALL loadPonds()
    END FUNCTION
    
    
    FUNCTION loadPonds():
        SET loading = TRUE
        
        TRY:
            GET current user ID from Firebase Auth
            IF user is not authenticated:
                RETURN
            
            QUERY Firestore:
                COLLECTION "users/[uid]/ponds"
                ORDER BY "createdAt" ascending
            
            FOR EACH pond document:
                EXTRACT:
                    - Pond ID
                    - Name
                    - Fish count
                    - Stocked date
                    - Created timestamp
                ADD to ponds list
            
            SET loading = FALSE
            
        CATCH error:
            LOG error
            SET loading = FALSE
    END FUNCTION
    
    
    FUNCTION showAddPondDialog():
        DECLARE name controller
        DECLARE fish count controller
        DECLARE selected date = today
        
        SHOW dialog:
            DISPLAY:
                - "Add New Pond" title with water icon
                - Pond name text field
                - Fish count number field (digits only)
                - Stocked date picker
                - "CANCEL" and "ADD POND" buttons
            
            ON "ADD POND":
                IF name is empty:
                    SHOW "Please enter pond name" error
                    RETURN
                
                IF fish count is empty:
                    SHOW "Please enter fish count" error
                    RETURN
                
                TRY:
                    GET user ID
                    CREATE new pond document in Firestore:
                        - name
                        - fishCount
                        - stockedDate
                        - createdAt timestamp
                    
                    SHOW "Pond added successfully!" message
                    RELOAD ponds list
                    CLOSE dialog
                    
                CATCH error:
                    SHOW "Failed to add pond" error
    END FUNCTION
    
    
    FUNCTION deletePond(pondId):
        SHOW confirmation dialog:
            "Are you sure you want to delete this pond?"
            
        IF confirmed:
            TRY:
                GET user ID
                DELETE pond document from Firestore
                DELETE all harvests sub-collection
                SHOW "Pond deleted" message
                RELOAD ponds list
                
            CATCH error:
                SHOW "Failed to delete pond" error
    END FUNCTION
    
    
    BUILD UI:
        DISPLAY:
            - Gradient header with "Pond Management" title
            
            IF loading:
                SHOW progress indicator
            
            ELSE IF ponds list is empty:
                SHOW empty state:
                    - Water drop icon
                    - "No Ponds Yet" message
                    - "Add your first pond to get started"
                    - "ADD POND" button
            
            ELSE:
                SHOW ponds list:
                    FOR EACH pond:
                        DISPLAY pond card:
                            - Pond name
                            - Fish count with icon
                            - Stocked date
                            - "View Details" button -> navigate to PondDetailScreen
                            - Delete icon button
            
            - Floating action button ("+") -> showAddPondDialog()
    END BUILD
END CLASS
```

### 6.2 POND DETAIL SCREEN (pond_detail_screen.dart)

```pseudocode
CLASS PondDetailScreen:
    RECEIVE pond ID as parameter
    DECLARE pond data map
    DECLARE harvest history list
    DECLARE loading state
    
    
    FUNCTION initState():
        CALL loadPondData()
    END FUNCTION
    
    
    FUNCTION loadPondData():
        SET loading = TRUE
        
        TRY:
            GET user ID
            
            // Load pond information
            GET pond document from Firestore:
                "users/[uid]/ponds/[pondId]"
            
            IF pond exists:
                STORE pond data
            
            // Load harvest history
            QUERY harvest sub-collection:
                "users/[uid]/ponds/[pondId]/harvests"
                ORDER BY "harvestDate" descending
            
            FOR EACH harvest document:
                EXTRACT:
                    - Fish harvested count
                    - Average weight
                    - Total weight
                    - Harvest date
                    - Notes
                ADD to harvest history list
            
            SET loading = FALSE
            
        CATCH error:
            LOG error
            SET loading = FALSE
    END FUNCTION
    
    
    FUNCTION updateFishCount():
        GET current fish count
        
        SHOW dialog:
            DISPLAY number input for new fish count
            
            ON confirm:
                TRY:
                    UPDATE pond document in Firestore:
                        SET fishCount = new value
                    
                    SHOW "Fish count updated" message
                    RELOAD pond data
                    
                CATCH error:
                    SHOW "Update failed" error
    END FUNCTION
    
    
    FUNCTION addHarvest():
        DECLARE fish harvested controller
        DECLARE average weight controller
        DECLARE notes controller
        DECLARE harvest date = today
        
        SHOW dialog:
            DISPLAY:
                - "Record Harvest" title
                - Fish harvested number field
                - Average weight number field (decimals allowed)
                - Harvest date picker
                - Notes text area
                - Calculated total weight (auto-calculate)
            
            ON save:
                VALIDATE all required fields
                
                CALCULATE total weight = fish harvested × average weight
                
                TRY:
                    CREATE harvest document in Firestore sub-collection
                    UPDATE pond fish count (subtract harvested amount)
                    
                    SHOW "Harvest recorded successfully!" message
                    RELOAD pond data
                    
                CATCH error:
                    SHOW "Failed to record harvest" error
    END FUNCTION
    
    
    FUNCTION deleteHarvest(harvestId):
        SHOW confirmation dialog
        
        IF confirmed:
            TRY:
                DELETE harvest document from Firestore
                SHOW "Harvest deleted" message
                RELOAD pond data
                
            CATCH error:
                SHOW "Failed to delete harvest" error
    END FUNCTION
    
    
    BUILD UI:
        DISPLAY:
            - App bar with pond name and back button
            
            IF loading:
                SHOW progress indicator
            
            ELSE:
                SHOW scrollable content:
                    - Pond info card:
                        * Current fish count (with edit button)
                        * Stocked date
                        * Days since stocking
                        * Total harvested (sum of all harvests)
                    
                    - Statistics cards:
                        * Average harvest weight
                        * Total weight harvested
                        * Harvest frequency
                    
                    - "Record New Harvest" button
                    
                    - Harvest history section:
                        IF history is empty:
                            SHOW "No harvests recorded yet"
                        ELSE:
                            FOR EACH harvest:
                                DISPLAY harvest card:
                                    - Date
                                    - Fish count
                                    - Average weight
                                    - Total weight
                                    - Notes
                                    - Delete button
    END BUILD
END CLASS
```

---

## 7. ANALYTICS & FEED CALCULATOR (analytics_screen.dart)

```pseudocode
CLASS AnalyticsScreen:
    DECLARE selected navigation index = 2
    DECLARE feed type controllers (5 types):
        - Fry Mash (kg)
        - Booster (kg)
        - Starter (kg)
        - Grower (kg)
        - Finisher (kg)
    
    DECLARE prices per kg (editable):
        - Fry Mash: ₱15.00
        - Booster: ₱16.00
        - Starter: ₱15.75
        - Grower: ₱15.00
        - Finisher: ₱16.00
    
    DECLARE calculated costs for each type
    DECLARE total cost
    
    
    FUNCTION calculateCosts():
        FOR EACH feed type:
            GET kg amount from controller
            CALCULATE cost = kg × price per kg
            UPDATE individual cost
        
        CALCULATE total cost = sum of all feed costs
        UPDATE UI
    END FUNCTION
    
    
    FUNCTION saveToHistory():
        IF total cost is 0 or negative:
            RETURN
        
        GET user ID
        IF not authenticated:
            SHOW "Please sign in to save history" message
            RETURN
        
        CREATE feed history document in Firestore:
            - Timestamp
            - All feed quantities (kg)
            - All feed prices
            - Total cost
            - User ID
        
        TRY:
            SAVE to Firestore collection "feedHistory"
            SHOW "Feed cost saved to history!" message
            CLEAR all inputs
            
        CATCH error:
            SHOW "Failed to save" error
    END FUNCTION
    
    
    FUNCTION clearInputs():
        CLEAR all feed quantity controllers
        SET all costs to 0
        UPDATE UI
    END FUNCTION
    
    
    FUNCTION editPrice(feedType, currentPrice):
        SHOW dialog:
            DISPLAY:
                - Current price for feed type
                - Number input field for new price
            
            ON save:
                UPDATE price for feed type
                RECALCULATE costs
                SHOW "Price updated" message
    END FUNCTION
    
    
    FUNCTION deleteHistoryEntry(entryId):
        SHOW confirmation dialog
        
        IF confirmed:
            TRY:
                DELETE document from Firestore
                SHOW "Entry deleted" message
                
            CATCH error:
                SHOW "Failed to delete" error
    END FUNCTION
    
    
    BUILD UI:
        DISPLAY:
            - Gradient header with "Feed Analytics" title
            
            - Main content area (scrollable):
                * Feed calculator card:
                    - For each feed type:
                        * Name and icon
                        * Kg input field
                        * Price per kg (with edit button)
                        * Calculated cost
                    
                    - Total cost display (large, emphasized)
                    - Action buttons:
                        * "CALCULATE" -> calculateCosts()
                        * "SAVE TO HISTORY" -> saveToHistory()
                        * "CLEAR" -> clearInputs()
                
                * Feed history section:
                    STREAM from Firestore "feedHistory" collection:
                        WHERE uid = current user
                        ORDER BY date descending
                    
                    IF history is empty:
                        SHOW "No feed calculations yet"
                    
                    ELSE:
                        FOR EACH history entry:
                            DISPLAY card:
                                - Date and time
                                - Feed breakdown (all types used)
                                - Total cost
                                - Delete button
            
            - Bottom navigation bar (Analytics selected)
    END BUILD
END CLASS
```

---

## 8. USER PROFILE & SETTINGS

### 8.1 PROFILE SCREEN (profile_screen.dart)

```pseudocode
CLASS ProfileScreen:
    DECLARE selected navigation index = 3
    DECLARE current user from Firebase Auth
    
    
    FUNCTION onNavBarTap(index):
        SET selected index = index
        NAVIGATE based on index (same as other screens)
    END FUNCTION
    
    
    FUNCTION getInitials(name, email):
        IF name exists and not empty:
            SPLIT name by space
            IF has 2+ parts:
                RETURN first letter of first word + first letter of second word
            ELSE:
                RETURN first 2 letters of name
        
        IF email exists:
            RETURN first 2 letters of email
        
        RETURN "JD" (default)
    END FUNCTION
    
    
    FUNCTION logout():
        SHOW confirmation dialog:
            "Are you sure you want to logout?"
        
        IF confirmed:
            SIGN OUT from Firebase Auth
            NAVIGATE to "/login" (clear navigation stack)
    END FUNCTION
    
    
    BUILD UI:
        GET display name = user name OR email prefix OR "John Doe"
        GET email = user email OR "farmer@example.com"
        GET initials = getInitials(name, email)
        
        DISPLAY:
            - Gradient header with "Profile" title
            
            - Main content area:
                * User profile card:
                    - Avatar circle with initials
                    - Display name
                    - Email address
                
                * Real-time statistics (from Firestore):
                    STREAM from Firestore:
                        - Total ponds count
                        - Total fish count (sum across all ponds)
                        - Total scans count
                        - Total feed costs
                    
                    DISPLAY stats grid:
                        - Ponds: [count] ponds
                        - Fish: [count] total fish
                        - Scans: [count] scans
                        - Feed Cost: ₱[amount]
                
                * Settings menu:
                    - Account Settings -> navigate to AccountSettingsScreen
                    - Notifications (with toggle switch)
                    - Language (dropdown)
                    - Help & Support
                    - About
                    - Logout button (red) -> logout()
            
            - Bottom navigation bar (Profile selected)
    END BUILD
END CLASS
```

### 8.2 ACCOUNT SETTINGS SCREEN (account_settings_screen.dart)

```pseudocode
CLASS AccountSettingsScreen:
    DECLARE form key
    DECLARE farm name controller
    DECLARE location controller
    DECLARE loading state
    DECLARE saving state
    DECLARE ponds list
    
    
    FUNCTION initState():
        CALL loadFarmData()
    END FUNCTION
    
    
    FUNCTION loadFarmData():
        SET loading = TRUE
        
        TRY:
            GET user ID
            
            // Load farm profile from Firestore
            GET user document: "users/[uid]"
            
            IF document exists:
                SET farm name from data
                SET location from data
            
            // Load ponds count
            QUERY ponds sub-collection count
            
            SET loading = FALSE
            
        CATCH error:
            LOG error
            SET loading = FALSE
    END FUNCTION
    
    
    FUNCTION saveFarmData():
        IF form is not valid:
            RETURN
        
        SET saving = TRUE
        
        TRY:
            GET user ID
            
            UPDATE or CREATE user document in Firestore:
                - farmName
                - location
                - updatedAt timestamp
            
            SHOW "Profile updated successfully!" message
            
        CATCH error:
            SHOW "Failed to update profile" error
            
        FINALLY:
            SET saving = FALSE
    END FUNCTION
    
    
    FUNCTION changePassword():
        DECLARE current password controller
        DECLARE new password controller
        DECLARE confirm password controller
        
        SHOW dialog:
            DISPLAY password change form:
                - Current password field
                - New password field
                - Confirm password field
            
            ON submit:
                IF new password != confirm password:
                    SHOW "Passwords don't match" error
                    RETURN
                
                TRY:
                    GET current user credentials
                    RE-AUTHENTICATE user with current password
                    UPDATE password to new password
                    SHOW "Password changed successfully!" message
                    
                CATCH error:
                    SHOW error message
    END FUNCTION
    
    
    FUNCTION deleteAccount():
        SHOW warning dialog:
            "This action cannot be undone. All your data will be permanently deleted."
        
        IF confirmed:
            SHOW password confirmation dialog
            
            IF password confirmed:
                TRY:
                    RE-AUTHENTICATE user
                    DELETE all user data from Firestore:
                        - User document
                        - All ponds
                        - All harvests
                        - All feed history
                    DELETE user account from Firebase Auth
                    NAVIGATE to login screen
                    
                CATCH error:
                    SHOW "Failed to delete account" error
    END FUNCTION
    
    
    BUILD UI:
        DISPLAY:
            - App bar with "Account Settings" title
            
            IF loading:
                SHOW progress indicator
            
            ELSE:
                SHOW scrollable form:
                    - Profile section:
                        * Email (read-only)
                        * Display name (editable)
                    
                    - Farm information section:
                        * Farm name input field
                        * Location input field
                        * Number of ponds (read-only)
                    
                    - "SAVE CHANGES" button -> saveFarmData()
                    
                    - Security section:
                        * "Change Password" button
                        * "Manage Ponds" button -> navigate to PondManagementScreen
                    
                    - Danger zone section:
                        * "Delete Account" button (red) -> deleteAccount()
    END BUILD
END CLASS
```

---

## 9. SHARED WIDGETS

### 9.1 APP LOGO (widgets/app_logo.dart)

```pseudocode
CLASS AppLogo:
    RECEIVE size parameter (default: 100)
    
    BUILD:
        RETURN Image widget:
            - Load from assets/logo.png
            - Width and height = size
            - Fit: contain
            - Error handling with placeholder
END CLASS
```

---

## 10. DATA MODELS & STRUCTURES

### 10.1 FIRESTORE DATABASE SCHEMA

```pseudocode
COLLECTION "users":
    DOCUMENT [userId]:
        - email: String
        - displayName: String
        - farmName: String (optional)
        - location: String (optional)
        - createdAt: Timestamp
        - updatedAt: Timestamp
        
        SUB-COLLECTION "ponds":
            DOCUMENT [pondId]:
                - name: String
                - fishCount: Number
                - stockedDate: Timestamp
                - createdAt: Timestamp
                
                SUB-COLLECTION "harvests":
                    DOCUMENT [harvestId]:
                        - fishHarvested: Number
                        - averageWeight: Number (kg)
                        - totalWeight: Number (kg)
                        - harvestDate: Timestamp
                        - notes: String
                        - createdAt: Timestamp


COLLECTION "feedHistory":
    DOCUMENT [entryId]:
        - uid: String (user ID reference)
        - date: Timestamp
        - fryMash: Number (kg)
        - booster: Number (kg)
        - starter: Number (kg)
        - grower: Number (kg)
        - finisher: Number (kg)
        - fryMashPrice: Number (₱/kg)
        - boosterPrice: Number (₱/kg)
        - starterPrice: Number (₱/kg)
        - growerPrice: Number (₱/kg)
        - finisherPrice: Number (₱/kg)
        - total: Number (₱)


COLLECTION "scanHistory" (TODO - for future implementation):
    DOCUMENT [scanId]:
        - uid: String
        - imagePath: String
        - scanDate: Timestamp
        - size: Number (cm)
        - stage: String
        - feedType: String
        - confidence: Number (%)
        - recommendations: Array of Strings
```

---

## 11. NAVIGATION FLOW

```pseudocode
APPLICATION START:
    ↓
WRAPPER SCREEN (Authentication Check)
    ↓
    ├─ User Authenticated → HOME SCREEN
    │   ↓
    │   ├─ Bottom Nav: Home (current)
    │   ├─ Bottom Nav: Scan → SCAN SCREEN
    │   │   ↓
    │   │   └─ Capture/Select Image → SCAN PREVIEW SCREEN
    │   │       ↓
    │   │       └─ Save Results → HOME SCREEN
    │   │
    │   ├─ Bottom Nav: Analytics → ANALYTICS SCREEN
    │   │   ↓
    │   │   └─ Calculate feed costs
    │   │   └─ View history
    │   │
    │   ├─ Bottom Nav: Profile → PROFILE SCREEN
    │   │   ↓
    │   │   ├─ Account Settings → ACCOUNT SETTINGS SCREEN
    │   │   │   ↓
    │   │   │   └─ Manage Ponds → POND MANAGEMENT SCREEN
    │   │   │       ↓
    │   │   │       └─ Pond Details → POND DETAIL SCREEN
    │   │   │           ↓
    │   │   │           └─ Record harvests, update fish count
    │   │   │
    │   │   └─ Logout → LOGIN SCREEN
    │   │
    │   └─ Quick Actions:
    │       ├─ Scan Fish → SCAN SCREEN
    │       ├─ Pond Management → POND MANAGEMENT SCREEN
    │       ├─ Feed Calculator → ANALYTICS SCREEN
    │       └─ View History → (stays on HOME)
    │
    └─ User Not Authenticated → LOGIN SCREEN
        ↓
        ├─ Forgot Password → FORGOT PASSWORD SCREEN
        │   ↓
        │   └─ Back to Login → LOGIN SCREEN
        │
        ├─ Sign Up → SIGNUP SCREEN
        │   ↓
        │   └─ Create Account → HOME SCREEN
        │
        └─ Login Success → HOME SCREEN
```

---

## 12. EXTERNAL SERVICES & INTEGRATIONS

```pseudocode
FIREBASE SERVICES:
    - Firebase Authentication:
        * Email/Password authentication
        * Google Sign-In
        * Password reset
        * User management
    
    - Cloud Firestore:
        * Real-time database
        * Document-based storage
        * Sub-collections for hierarchical data
        * Real-time listeners (StreamBuilder)
    
    - Firebase Storage (configured but not yet used):
        * Image storage for scan photos
        * User profile pictures


IMAGE PICKER:
    - Camera capture
    - Gallery selection
    - Image quality optimization
    - Max resolution limits (1920x1080)


GOOGLE SIGN-IN:
    - OAuth2 authentication
    - Google account integration
    - Profile data retrieval


AI/ML MODEL (TODO - Mock Implementation):
    - Fish size detection
    - Growth stage classification
    - Feed recommendation system
    - Confidence scoring
    
    MOCK ANALYSIS:
        INPUT: Image file path
        OUTPUT:
            - Size: Number (cm)
            - Stage: String ("Fry", "Fingerling", "Grower", "Finisher")
            - Stage number: Number (1-4)
            - Feed type: String
            - Feed amount: String
            - Feed frequency: String
            - Confidence: Number (%)
            - Next stage info
            - Recommendations: Array of Strings
```

---

## 13. BUSINESS LOGIC & ALGORITHMS

### 13.1 FEED COST CALCULATION

```pseudocode
FUNCTION calculateFeedCost():
    INPUT:
        - feedType1_kg: Number
        - feedType1_price: Number per kg
        ... (for all 5 feed types)
    
    ALGORITHM:
        FOR EACH feed type:
            individual_cost = quantity_kg × price_per_kg
        
        total_cost = SUM of all individual costs
    
    OUTPUT:
        - Individual costs for each feed type
        - Total cost in Philippine Pesos (₱)
END FUNCTION
```

### 13.2 HARVEST CALCULATION

```pseudocode
FUNCTION calculateHarvest():
    INPUT:
        - fish_harvested: Number
        - average_weight_per_fish: Number (kg)
    
    ALGORITHM:
        total_weight = fish_harvested × average_weight_per_fish
        
        UPDATE pond:
            current_fish_count = current_fish_count - fish_harvested
    
    OUTPUT:
        - Total weight harvested (kg)
        - Updated fish count in pond
END FUNCTION
```

### 13.3 GROWTH TRACKING (Sample Data)

```pseudocode
FUNCTION calculateGrowthMetrics():
    INPUT:
        - current_size: Number (cm)
        - previous_size: Number (cm)
        - days_elapsed: Number
    
    ALGORITHM:
        size_increase = current_size - previous_size
        growth_rate = (size_increase / previous_size) × 100
        weekly_growth = size_increase / (days_elapsed / 7)
    
    OUTPUT:
        - Growth rate: Percentage
        - Weekly growth: cm per week
END FUNCTION
```

### 13.4 FEED STAGE DETERMINATION (Mock AI)

```pseudocode
FUNCTION determineFeedStage(fishSize_cm):
    IF fishSize_cm < 5:
        RETURN stage = "Fry", feed = "Fry Mash"
    
    ELSE IF fishSize_cm >= 5 AND fishSize_cm < 8:
        RETURN stage = "Fingerling", feed = "Booster"
    
    ELSE IF fishSize_cm >= 8 AND fishSize_cm < 12:
        RETURN stage = "Starter", feed = "Starter Feed"
    
    ELSE IF fishSize_cm >= 12 AND fishSize_cm < 18:
        RETURN stage = "Grower", feed = "Grower Feed"
    
    ELSE IF fishSize_cm >= 18:
        RETURN stage = "Finisher", feed = "Finisher Feed"
    
    OUTPUT:
        - Growth stage: String
        - Recommended feed type: String
END FUNCTION
```

---

## 14. ERROR HANDLING & VALIDATION

```pseudocode
GLOBAL ERROR HANDLING:
    
    TRY-CATCH blocks for:
        - Firebase operations (auth, database)
        - Image capture/selection
        - Form submissions
        - Network operations
    
    ERROR TYPES:
        - FirebaseAuthException:
            * user-not-found
            * wrong-password
            * invalid-email
            * email-already-in-use
            * weak-password
        
        - FirebaseException:
            * permission-denied
            * unavailable
            * not-found
        
        - Generic exceptions:
            * Network errors
            * File system errors
            * Null pointer errors
    
    USER FEEDBACK:
        - SnackBar messages for errors
        - Loading indicators during operations
        - Confirmation dialogs for destructive actions
        - Form validation messages


FORM VALIDATION:
    
    EMAIL validation:
        - Not empty
        - Contains "@" symbol
        - Valid email format
    
    PASSWORD validation:
        - Minimum 6 characters
        - Not empty
    
    NUMBER validation:
        - Digits only for fish count
        - Decimals allowed for weights
        - Positive numbers only
    
    TEXT validation:
        - Not empty for required fields
        - Maximum length limits
```

---

## 15. STATE MANAGEMENT

```pseudocode
STATE MANAGEMENT APPROACH: StatefulWidget with setState()

WIDGET STATE:
    - Loading states (bool flags)
    - Form data (TextEditingControllers)
    - Navigation index (int)
    - List data (arrays from Firestore)
    - Dialog visibility (bool flags)
    - Error messages (String)


REAL-TIME DATA SYNC:
    USING StreamBuilder:
        LISTEN to Firestore collections
        AUTOMATICALLY rebuild UI on data changes
        
        EXAMPLE:
            StreamBuilder<QuerySnapshot>(
                stream: Firestore.collection('users/[uid]/ponds')
                builder: rebuild widget on new data
            )


DATA PERSISTENCE:
    - Firebase Authentication state (persistent sessions)
    - Cloud Firestore (automatic sync)
    - Local state reset on app restart
```

---

## 16. UI/UX PATTERNS

```pseudocode
DESIGN SYSTEM:
    
    COLORS:
        - Primary Blue: #0066CC
        - Secondary Blue: #00B4D8
        - Accent Purple: #4B33A8
        - Success Green: #4CAF50
        - Error Red: #F44336
        - Background: #F5F7FA
        - White: #FFFFFF
    
    TYPOGRAPHY:
        - Headings: Bold, 24-32px
        - Subheadings: Semi-bold, 18px
        - Body: Regular, 14-16px
        - Captions: Regular, 12-13px
    
    COMPONENTS:
        - Gradient Headers (blue gradient)
        - Rounded Cards (border-radius: 16-20px)
        - Elevated Buttons (filled, rounded)
        - Outlined Buttons (border only)
        - Floating Action Buttons (FAB)
        - Bottom Navigation Bar (4 items)
        - Modal Bottom Sheets
        - Alert Dialogs with rounded corners
        - Snackbar notifications (floating, rounded)
    
    ICONS:
        - Material Icons library
        - Contextual colors
        - 20-24px standard size
    
    SPACING:
        - Padding: 8px, 16px, 24px
        - Margins: 8px, 16px
        - Gap between elements: 12-16px
    
    ANIMATIONS:
        - Page transitions (default Flutter)
        - Loading spinners
        - Fade-in for images
        - Slide-up for bottom sheets
```

---

## 17. SECURITY CONSIDERATIONS

```pseudocode
SECURITY RULES (Firebase):
    
    AUTHENTICATION:
        - All users must be authenticated
        - Email verification (optional)
        - Password strength requirements
        - Session management
    
    FIRESTORE RULES:
        COLLECTION "users":
            - Users can only read/write their own data
            - UID-based access control
        
        COLLECTION "feedHistory":
            - Users can only access entries with their UID
            - No cross-user data access
        
        SUB-COLLECTIONS:
            - Inherits parent document permissions
            - Owner-only access
    
    DATA VALIDATION:
        - Server-side validation in Firestore rules
        - Client-side validation in Flutter forms
        - Sanitize user inputs
        - Type checking for all fields


BEST PRACTICES:
    - Never expose API keys in code (use firebase_options.dart)
    - Use environment variables for sensitive data
    - Implement proper error handling
    - Don't log sensitive information
    - Use HTTPS for all network calls
    - Validate all user inputs
```

---

## 18. PERFORMANCE OPTIMIZATIONS

```pseudocode
OPTIMIZATION STRATEGIES:
    
    IMAGE HANDLING:
        - Compress images before upload (85% quality)
        - Limit max resolution (1920x1080)
        - Lazy loading for lists
        - Cache images locally
    
    DATABASE QUERIES:
        - Use indexed fields for sorting
        - Limit query results
        - Paginate large lists
        - Use StreamBuilder for real-time updates
        - Cache frequently accessed data
    
    UI RENDERING:
        - Const constructors for static widgets
        - Avoid rebuilding entire trees
        - Use ListView.builder for long lists
        - Implement pagination for feeds
    
    NETWORK:
        - Minimize Firestore reads
        - Batch write operations
        - Offline persistence enabled
        - Retry logic for failed operations
```

---

## 19. FUTURE ENHANCEMENTS (TODO)

```pseudocode
PLANNED FEATURES:
    
    1. ACTUAL AI/ML INTEGRATION:
        - Train custom fish detection model
        - Implement TensorFlow Lite or ML Kit
        - Real-time size measurement
        - Disease detection
        - Growth prediction algorithms
    
    2. WATER QUALITY MONITORING:
        - pH levels tracking
        - Temperature logging
        - Oxygen levels
        - Automated alerts
    
    3. FEEDING SCHEDULE:
        - Automated reminders
        - Feed consumption tracking
        - Inventory management
        - Feeding recommendations based on weather
    
    4. REPORTS & ANALYTICS:
        - PDF report generation
        - Export to Excel
        - Financial reports (revenue, costs)
        - Growth charts and graphs
        - ROI calculator
    
    5. MULTI-USER/TEAM:
        - Farm worker accounts
        - Role-based permissions
        - Activity logs
        - Shared farm management
    
    6. MARKETPLACE INTEGRATION:
        - Buy feed online
        - Sell harvest
        - Price tracking
        - Order management
    
    7. WEATHER INTEGRATION:
        - Weather forecasts
        - Feeding adjustments based on weather
        - Storm alerts
    
    8. OFFLINE MODE:
        - Full offline functionality
        - Sync when online
        - Local database cache
    
    9. NOTIFICATIONS:
        - Push notifications
        - Feeding reminders
        - Harvest reminders
        - Alert notifications
    
    10. SOCIAL FEATURES:
        - Community forum
        - Best practices sharing
        - Expert consultation
        - Success stories
```

---

## 20. SYSTEM DEPENDENCIES

```pseudocode
FLUTTER PACKAGES (pubspec.yaml):
    
    CORE:
        - flutter_sdk
        - dart_sdk
    
    FIREBASE:
        - firebase_core
        - firebase_auth
        - cloud_firestore
        - firebase_storage
    
    AUTHENTICATION:
        - google_sign_in
    
    IMAGE:
        - image_picker
    
    UI/UX:
        - material_design (built-in)
    
    UTILITIES:
        - path_provider
    
    PLATFORM SPECIFIC:
        - Android SDK
        - iOS SDK
        - Web support


BUILD CONFIGURATION:
    - Android: Gradle, Kotlin
    - iOS: CocoaPods, Swift
    - Minimum SDK versions specified
    - Firebase configuration files
```

---

## END OF PSEUDOCODE

```
This pseudocode represents the complete Tilapia Manager system 
architecture, covering all screens, features, data flows, and 
business logic. It can serve as documentation for:

- Understanding the system structure
- Onboarding new developers
- Planning new features
- Debugging issues
- Code reviews
- System architecture discussions
```
