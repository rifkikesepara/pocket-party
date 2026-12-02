@tool
extends EditorPlugin

class AndroidExport extends EditorExportPlugin:
	func _get_name() -> String:
		return "PocketPartyAndroidBLE"

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _export_begin(features: PackedStringArray, _debug: bool, _path: String, _flags: int) -> void:
		if not features.has("android"):
			return
		var directory := ProjectSettings.globalize_path("res://android/build/src/main/java/com/pocketparty/ble")
		var error := DirAccess.make_dir_recursive_absolute(directory)
		if error == OK:
			error = DirAccess.copy_absolute(ProjectSettings.globalize_path("res://addons/ble_android/PocketPartyBLE.kt"), directory.path_join("PocketPartyBLE.kt"))
		if error != OK:
			push_error("Android Bluetooth kaynağı kopyalanamadı: " + error_string(error))

	func _get_android_manifest_application_element_contents(_platform: EditorExportPlatform, _debug: bool) -> String:
		return '<meta-data android:name="org.godotengine.plugin.v2.PocketPartyBLE" android:value="com.pocketparty.ble.PocketPartyBLE"/>'

	func _get_android_manifest_element_contents(_platform: EditorExportPlatform, _debug: bool) -> String:
		return """
<uses-feature android:name="android.hardware.bluetooth_le" android:required="false"/>
<uses-permission android:name="android.permission.BLUETOOTH" android:maxSdkVersion="30"/>
<uses-permission android:name="android.permission.BLUETOOTH_ADMIN" android:maxSdkVersion="30"/>
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" android:maxSdkVersion="30"/>
<uses-permission android:name="android.permission.BLUETOOTH_SCAN" android:usesPermissionFlags="neverForLocation"/>
<uses-permission android:name="android.permission.BLUETOOTH_CONNECT"/>
<uses-permission android:name="android.permission.BLUETOOTH_ADVERTISE"/>
"""

var exporter := AndroidExport.new()

func _enter_tree() -> void:
	add_export_plugin(exporter)

func _exit_tree() -> void:
	remove_export_plugin(exporter)
