# Called only from Python (Chaquopy reflection), so R8 sees no Kotlin caller
# and would strip it: finished downloads would then reach Music/tunedeck/
# only at the next app launch. Verify after a release build with
#   grep downloadFinished build/app/outputs/mapping/release/usage.txt
# (must print nothing: usage.txt lists what R8 removed).
-keep class com.kuhy.tunedeck.CoreHost$DownloadListener { *; }
