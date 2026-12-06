# Bag item use after 12.1.7

2026-12-06: The reported forbidden action reaches Blizzard's normal
ContainerFrameItemButtonMixin:OnClick and ContainerFrameItemButton_OnClick,
ending at UseContainerItem. The earlier initialization-signature fix alone
does not address this path.

## Source evidence

Compared the tagged ContainerFrame.lua files from
https://github.com/Gethe/wow-ui-source/compare/12.1.5..12.1.7 and inspected the
local BlizzardInterfaceCode/Interface/AddOns/Blizzard_UIPanels_Game/Mainline/ContainerFrame.lua.
In 12.1.7, OnClick (local line 1678) newly reads IsExtended before checking
gamepad mode. This read happens for mouse clicks too. Initialize (line 1885)
and UpdateItems (line 1178) both call UpdateExtended. UpdateExtended (line
2052) writes isExtended through SetIsExtended, which assigns a Lua field.

MyBags initializes reagent buttons in an addon hook and replaces the combined
bag iterator. These paths can taint isExtended writes. Reading that field in
the new click condition can therefore taint the later protected item-use call.

## Change and validation

ContainerFrameMyBagsMixin.lua hooks SetIsExtended on each combined-bag item
button once. The hook passes Blizzard's calculated boolean to Blizzard's
original setter through securecallfunction. Initial values are reapplied when
slots are generated, covering ordinary bags as well as reagent bags. Later
updates and pooled reuse retain the hook. The click handler and locked-slot
calculation remain Blizzard-owned.

The new tests/bag_item_use_taint_test.lua models execution and field taint.
It failed before the fix and passes afterward, covering initial state,
refreshes, pooled reuse, item locations, and the locked-slot gamepad prompt.
All 27 test suites pass. No existing tests were removed or replaced.

Standard Lua cannot validate WoW's security engine. In game, reload the UI,
open bags, use an item, trigger a bag refresh and reopen bags, then use an item
again. Include a reagent bag and check item use in combat and after opening
or switching bank tabs. Confirm no new ADDON_ACTION_FORBIDDEN reports.

The latest local release tag is 12.1.7.-4.3 at c196c98. The changelog retains
that exact tag as the cutoff; release notes now describe the new item-use fix.
