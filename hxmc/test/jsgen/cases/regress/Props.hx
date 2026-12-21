package regress;

// a module-level property with no storage (only an inline getter), of a module only a split uses: the split's
// file exported every field of its module, the property too, which has no binding (a ReferenceError as it loaded)
class Settings {
	public static final live = new Settings();

	public var grip = 2;

	public function new() {}
}

private var settings(get, never):Settings;

private inline function get_settings() return Settings.live;

function grip() return settings.grip * 3;
