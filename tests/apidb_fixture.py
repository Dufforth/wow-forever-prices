"""A tiny made-up source tree shaped like the two Forever sources, so the API catalog tests run without the download."""
from pathlib import Path

DOC_DIR = "wow-ui-source/Interface/AddOns/Blizzard_APIDocumentationGenerated"
RES_DIR = "blizzard-interface-resources/Resources"

WIDGETS_DOC = '''local Widgets =
{
	Name = "Widgets",
	Type = "System",
	Namespace = "C_Widgets",
	Environment = "All",

	Functions =
	{
		{
			Name = "GetWidgetCount",
			Type = "Function",
			Documentation = { "Counts the widgets of one kind." },
			SecretArguments = "AllowedWhenUntainted",
			SecretWhenUnitPowerRestricted = true,
			MayReturnNothing = true,

			Arguments =
			{
				{ Name = "kind", Type = "WidgetKind", Nilable = false, Default = "Round" },
				{ Name = "owner", Type = "UnitToken", Nilable = true },
			},

			Returns =
			{
				{ Name = "count", Type = "number", Nilable = true },
			},
		},
		{
			Name = "PingWidgets",
			Type = "Function",
			IsProtectedFunction = true,
		},
	},

	Events =
	{
		{
			Name = "WidgetSpun",
			Type = "Event",
			LiteralName = "WIDGET_SPUN",
			SynchronousEvent = true,
			SecretWhenUnitSpellCastRestricted = true,
			Payload =
			{
				{ Name = "widgetID", Type = "number", Nilable = false },
				{ Name = "speed", Type = "number", Nilable = true },
			},
		},
	},

	Tables =
	{
		{
			Name = "WidgetKind",
			Type = "Enumeration",
			NumValues = 2,
			MinValue = 0,
			MaxValue = 1,
			Fields =
			{
				{ Name = "Round", Type = "WidgetKind", EnumValue = 0 },
				{ Name = "Square", Type = "WidgetKind", EnumValue = 1 },
			},
		},
		{
			Name = "WidgetInfo",
			Type = "Structure",
			Fields =
			{
				{ Name = "label", Type = "cstring", Nilable = false },
				{ Name = "weight", Type = "number", Nilable = true },
			},
		},
		{
			Name = "WidgetConstants",
			Type = "Constants",
			Values =
			{
				{ Name = "MAX_WIDGETS", Type = "number", Value = 40 },
				{ Name = "FIRST_KIND", Type = "WidgetKind", Value = Enum.WidgetKind.Round },
			},
		},
		{
			Name = "WidgetDoneCallback",
			Type = "CallbackType",
			Arguments =
			{
				{ Name = "ok", Type = "bool", Nilable = false },
			},
		},
	},

	Predicates =
	{
	},
};

APIDocumentation:AddDocumentationTable(Widgets);'''

GIZMO_DOC = '''local Gizmo =
{
	Name = "Gizmo",
	Type = "System",
	Environment = "All",

	Functions =
	{
		{
			Name = "GizmoSpin",
			Type = "Function",

			Arguments =
			{
				{ Name = "turns", Type = "number", Nilable = false },
			},

			Returns =
			{
				{ Name = "done", Type = "bool", Nilable = false },
			},
		},
	},

	Events =
	{
	},

	Tables =
	{
	},
};

APIDocumentation:AddDocumentationTable(Gizmo);'''

SPINNER_DOC = '''local SpinnerAPI =
{
	Name = "SpinnerAPI",
	Type = "ScriptObject",
	Environment = "All",
	ObjectType = "Userdata",

	Functions =
	{
		{
			Name = "Spin",
			Type = "Function",
			Documentation = { "Turns the spinner." },
			Arguments = {},
		},
	},

	Events =
	{
	},

	Tables =
	{
	},
};

APIDocumentation:AddDocumentationTable(SpinnerAPI);'''

EVIL_DOC = '''local f = io.open("evil.txt", "w")
os.execute("echo pwned")
APIDocumentation:AddDocumentationTable({Name = "Evil", Type = "System"});'''

LOOP_DOC = "while true do end"

LISTS = {
    "GlobalAPI.lua": 'local GlobalAPI = {\n\t"C_Widgets.GetWidgetCount",\n\t"C_Widgets.PingWidgets",\n\t"C_Widgets.SecretlyAdded",\n\t"GizmoSpin",\n\t"GizmoUndocumented",\n}\n\nreturn GlobalAPI\n',
    "Events.lua": 'local Events = {\n\tWidgets = {\n\t\t"WIDGET_SPUN",\n\t\t"WIDGET_UNDOCUMENTED",\n\t},\n}\n\nreturn Events\n',
    "LuaEnum.lua": 'Enum = {\n\tWidgetKind = {\n\t\tRound = 0,\n\t\tSquare = 1,\n\t},\n\tOnlyListed = {\n\t\tAlpha = 0x1,\n\t\tBeta = 0x2,\n\t},\n}\nLE_WIDGET_FLAG_A = 1\nConstants = {\n\tWidgetConstants = {\n\t\tMAX_WIDGETS = 40,\n\t\tONLY_LISTED = 7,\n\t},\n}\n',
    "CVars.lua": 'local CVars = {\n\tvar = {\n\t\t-- var = default, category, account, character, secure, help\n\t\t["widgetQuality"] = {"2", 5, true, false, false, "How nice widgets look"},\n\t},\n\tcommand = {\n\t\t["ActionCam"] = {4, "Camera tweaks"},\n\t},\n}\nlocal PTR = {\n\tvar = {\n\t\t["ptrOnly"] = {"1", 0, false, false, false, "x"},\n\t},\n}\n\nreturn {CVars, PTR}\n',
    "Templates.lua": 'local Templates = {\n\t["WidgetButtonTemplate"] = {type = "Button", mixin = "WidgetButtonMixin", inherits = "WidgetBaseTemplate"},\n\t["WidgetBaseTemplate"] = {type = "Frame"},\n}\n\nreturn Templates\n',
    "Mixins.lua": 'local Mixins = {\n\t"WidgetButtonMixin",\n\t"WidgetPanelMixin",\n}\n\nreturn Mixins\n',
    "Frames.lua": 'local Frames = {\n\t"WidgetFrame",\n}\n\nreturn Frames\n',
    "FrameXML.lua": 'local FrameXML = {\n\t"WidgetUtil.Shuffle",\n\t"WidgetFrame_OnLoad",\n}\n\nreturn FrameXML\n',
    "WidgetAPI.lua": 'local WidgetAPI = {\n\tFrame = {\n\t\tinherits = {},\n\t\tmethods = {\n\t\t\t"GetWidth",\n\t\t\t"SetShown",\n\t\t},\n\t},\n\tButton = {\n\t\tinherits = {"Frame"},\n\t\tmethods = {\n\t\t\t"Click",\n\t\t},\n\t},\n}\n\nreturn WidgetAPI\n',
    "ScriptObjectAPI.lua": 'local ScriptObjectAPI = {\n\tSpinnerAPI = {\n\t\t"Spin",\n\t\t"Stop",\n\t},\n}\n\nreturn ScriptObjectAPI\n',
    "GlobalStrings/enUS.lua": '_G["WIDGET_GREETING"] = "Hello widget";\n_G["WIDGET_ONLY_EN"] = "Only here";\n',
    "GlobalStrings/esES.lua": '_G["WIDGET_GREETING"] = "Hola artilugio (ES)";\n_G["WIDGET_ONLY_EN"] = "Solo aqui";\n',
    "GlobalStrings/esMX.lua": '_G["WIDGET_GREETING"] = "Hola artilugio (MX)";\n_G["WIDGET_ONLY_EN"] = "Solo aqui";\n',
}

USAGE_LUA = '''-- C_Widgets.GetWidgetCount is only mentioned in this comment
local n = C_Widgets.GetWidgetCount(Enum.WidgetKind.Round)
frame:RegisterEvent("WIDGET_SPUN")
local done = GizmoSpin(3)
frame:SetShown(false)
'''

USAGE_XML = '<Ui><Frame name="X"><Scripts><OnLoad>GizmoSpin(1)</OnLoad></Scripts></Frame></Ui>\n'


def _write(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8", newline="\n")


def make_sources(root: Path, extra_docs: dict | None = None) -> Path:
    """Write the sample tree under root and return root."""
    docs = {"WidgetsDocumentation.lua": WIDGETS_DOC, "GizmoDocumentation.lua": GIZMO_DOC, "SpinnerAPIDocumentation.lua": SPINNER_DOC}
    docs.update(extra_docs or {})
    for name, text in docs.items():
        _write(root / DOC_DIR / name, text)
    for name, text in LISTS.items():
        _write(root / RES_DIR / name, text)
    _write(root / "wow-ui-source/version.txt", "9.9.9.12345\n")
    _write(root / "wow-ui-source/Interface/AddOns/Blizzard_Sample/Sample.lua", USAGE_LUA)
    _write(root / "wow-ui-source/Interface/AddOns/Blizzard_Sample/Sample.xml", USAGE_XML)
    return root
