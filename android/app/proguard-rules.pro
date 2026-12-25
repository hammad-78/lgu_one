# flutter_local_notifications stores scheduled class alarms as JSON with these
# names. Without this a release build could not read them back after a restart
# or an app update.
-keep class com.dexterous.flutterlocalnotifications.** { *; }
