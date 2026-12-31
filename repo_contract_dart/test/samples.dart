/// Texts that the twin tests start from.
library;

/// Gradle scripts, in Kotlin and in Groovy.
const List<String> gradleSamples = [
  r'''
// a { comment } with braces
android {
    namespace = "com.kuhy.demo" /* { block comment } */
    defaultConfig {
        applicationId = "com.kuhy.demo"
        manifestPlaceholders["appLabel"] = "Demo"
        versionName = "${flutter.versionName}"
    }
    flavorDimensions += "store"
    productFlavors {
        create("daily") {
            dimension = "store"
            manifestPlaceholders["appLabel"] =
                "Daily"
        }
        create("sandbox") {
            applicationIdSuffix = ".sandbox"
            manifestPlaceholders["appLabel"] = "Demo SANDBOX"
        }
    }
    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("debug")
        }
        getByName("debug") {
            applicationIdSuffix = ".debug"
        }
    }
}
''',
  '''
android {
    defaultConfig {
        manifestPlaceholders = [appLabel: 'Demo', other: "x"]
        applicationIdSuffix ".everything"
    }
    buildTypes {
        debug {
            applicationIdSuffix '.debug'
            manifestPlaceholders.appLabel = "Debug"
        }
        profile {
            manifestPlaceholders.put("appLabel", labelFor("profile"))
        }
    }
    productFlavors {
        beta {
            manifestPlaceholders += mapOf("appLabel" to "Beta")
        }
    }
}
''',
  '''
android {
    defaultConfig {
        applicationId = "com.kuhy.demo"
    }
}
''',
  '''
android {
    productFlavors {
        create("daily") { dimension = "store" }
        create("sandbox") { applicationIdSuffix = ".sandbox" }
    }
}
''',
];

/// Manifests: a main one, and those of variants.
const List<String> manifestSamples = [
  '''
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <application android:label="Demo">
        <activity android:name=".MainActivity">
            <intent-filter>
                <action android:name="android.intent.action.MAIN"/>
                <category android:name="android.intent.category.LAUNCHER"/>
            </intent-filter>
        </activity>
    </application>
</manifest>
''',
  r'''
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <application android:label="${appLabel}">
        <activity android:name=".MainActivity" android:label="@string/name">
            <intent-filter>
                <action android:name="android.intent.action.MAIN"/>
                <category android:name="android.intent.category.LAUNCHER"/>
            </intent-filter>
        </activity>
    </application>
</manifest>
''',
  '''
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <application android:label="@string/name">
        <activity android:name=".MainActivity">
            <intent-filter>
                <action android:name="android.intent.action.MAIN"/>
                <category android:name="android.intent.category.LAUNCHER"/>
            </intent-filter>
        </activity>
    </application>
</manifest>
''',
  '''
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <application android:label="Demo">
        <activity android:name="com.x.MainActivity" android:label="Other app">
            <intent-filter>
                <action android:name="android.intent.action.MAIN"/>
                <category android:name="android.intent.category.LAUNCHER"/>
            </intent-filter>
        </activity>
    </application>
</manifest>
''',
  '''
<manifest xmlns:android="http://schemas.android.com/apk/res/android" xmlns:tools="http://schemas.android.com/tools">
    <application>
        <activity android:name=".MainActivity">
            <intent-filter>
                <action android:name="android.intent.action.MAIN"/>
                <category android:name="android.intent.category.LAUNCHER" tools:node="remove"/>
            </intent-filter>
        </activity>
    </application>
</manifest>
''',
  '''
<manifest xmlns:android="http://schemas.android.com/apk/res/android" xmlns:tools="http://schemas.android.com/tools">
    <application>
        <activity android:name="com.x.MainActivity">
            <intent-filter>
                <action android:name="android.intent.action.MAIN"/>
                <category android:name="android.intent.category.LAUNCHER" tools:node="remove"/>
            </intent-filter>
        </activity>
    </application>
</manifest>
''',
  '''
<manifest xmlns:android="http://schemas.android.com/apk/res/android" xmlns:tools="http://schemas.android.com/tools">
    <application>
        <activity android:name=".MainActivity">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" tools:node="remove"/>
                <category android:name="android.intent.category.LAUNCHER" tools:node="remove"/>
            </intent-filter>
        </activity>
    </application>
</manifest>
''',
  '''
<manifest xmlns:android="http://schemas.android.com/apk/res/android" xmlns:tools="http://schemas.android.com/tools">
    <application>
        <activity android:name=".MainActivity">
            <intent-filter>
                <action android:name="android.intent.action.MAIN"/>
                <category android:name="android.intent.category.LAUNCHER"/>
            </intent-filter>
        </activity>
    </application>
</manifest>
''',
];

/// Bits of gradle that a random change may add.
const List<String> gradleBits = [
  '''{''',
  '''}''',
  '''"''',
  "'",
  r'''\''',
  '''//''',
  '''/*''',
  '''*/''',
  '''"""''',
  '\n',
  ''';''',
  '''appLabel''',
  '''applicationIdSuffix''',
  '''manifestPlaceholders''',
  '''[''',
  ''']''',
  '''(''',
  ''')''',
  '''=''',
  '''+=''',
  '''to''',
  ''':''',
  r'''$''',
  '''productFlavors''',
  '''buildTypes''',
  '''.''',
  '''putAll''',
  '''<T>''',
  '''ż''',
  ''' ''',
];
