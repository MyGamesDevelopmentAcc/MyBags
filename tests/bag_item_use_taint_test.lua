-- Model the execution/field taint relevant to Blizzard's 12.1.7 click path.
-- Lua cannot reproduce WoW's security engine; this verifies the secure setter
-- boundary and slot behavior, with final verification still required in game.
local executionTainted = false
local usedItems = {}
local lockedSlotPrompts = 0
local extendedStateTainted = {}

Enum = {
    BagIndex = { Backpack = 0, ReagentBag = 5 },
    PlayerInteractionType = { Banker = 1, CharacterBanker = 2, AccountBanker = 3 },
}
BankFrame_Open = function() end
RegisterPlayerInteraction = function() end
Mixin = function(target, source)
    for key, value in pairs(source) do target[key] = value end
end
securecallfunction = function(fn, ...)
    local previous = executionTainted
    executionTainted = false
    fn(...)
    executionTainted = previous
end
local hookCounts = {}
hooksecurefunc = function(target, methodName, callback)
    local original = target[methodName]
    target[methodName] = function(...)
        original(...)
        callback(...)
    end
    hookCounts[target] = (hookCounts[target] or 0) + 1
end
ContainerFrame_GetContainerNumSlots = function() return 2, 2 end
ContainerFrameCombinedBagsMixin = {}
ContainerFrameItemButtonMixin = {}

function ContainerFrameItemButtonMixin:SetIsExtended(isExtended)
    self.isExtended = isExtended
    extendedStateTainted[self] = executionTainted
end

function ContainerFrameItemButtonMixin:IsExtended()
    executionTainted = executionTainted or extendedStateTainted[self]
    return not not self.isExtended
end

function ContainerFrameItemButtonMixin:UpdateExtended()
    local oldIsExtended = self:IsExtended()
    self:SetIsExtended(self.slotID > 2)
    self.extendedStateChanged = self:IsExtended() ~= oldIsExtended
end

function ContainerFrameItemButtonMixin:Initialize(containerFrame, bag, slot)
    self.containerFrame, self.bagID, self.slotID = containerFrame, bag, slot
    self:UpdateExtended()
end

function ContainerFrameItemButtonMixin:OnClick()
    -- 12.1.7 reads IsExtended before checking whether gamepad mode is active.
    if self:IsExtended() and self.gamepad then
        lockedSlotPrompts = lockedSlotPrompts + 1
        return
    end
    assert(not executionTainted, "UseContainerItem blocked by tainted extended-slot state")
    usedItems[#usedItems + 1] = { bag = self.bagID, slot = self.slotID }
end

local pool = {}
ContainerFrameCombinedBags = {
    Items = {},
    AcquireNewItemButton = function(self)
        local index = #self.Items + 1
        if not pool[index] then
            pool[index] = setmetatable({}, { __index = ContainerFrameItemButtonMixin })
        end
        self.Items[index] = pool[index]
        return pool[index]
    end,
    UpdateItemSlots = function(self)
        self.Items = {}
        self:AcquireNewItemButton():Initialize(self, 0, 1)
        self:AcquireNewItemButton():Initialize(self, 0, 3) -- Locked backpack slot.
    end,
    SetBagSize = function() end,
    MatchesBagID = function() end,
}
local AddonNS = { Collapsed = { isCollapsed = function() end }, Const = { ITEM_SPACING = 4 } }
assert(loadfile("ContainerFrameMyBagsMixin.lua"))("MyBags", AddonNS)

for refresh = 1, 2 do
    executionTainted = true
    ContainerFrameCombinedBags:UpdateItemSlots()
    assert(#ContainerFrameCombinedBags.Items == 4, "ordinary and reagent slots are retained")
    for _, button in ipairs(ContainerFrameCombinedBags.Items) do
        assert(not extendedStateTainted[button], "initialization must leave extended-slot state secure")
        executionTainted = true
        button:UpdateExtended() -- Customized bag enumeration can taint later updates too.
        assert(not extendedStateTainted[button], "refresh must leave extended-slot state secure")
        assert(button.isExtended == (button.slotID > 2), "Blizzard's locked-slot calculation is preserved")
        executionTainted = false
        button.gamepad = false
        button:OnClick()
        local used = usedItems[#usedItems]
        assert(used.bag == button.bagID and used.slot == button.slotID, "click retains item location")
        assert(hookCounts[button] == 1, "pooled buttons must only be hooked once")
    end
end

local lockedButton = ContainerFrameCombinedBags.Items[2]
executionTainted = false
lockedButton.gamepad = true
local previousUses = #usedItems
lockedButton:OnClick()
assert(lockedSlotPrompts == 1 and #usedItems == previousUses, "gamepad locked slots retain Blizzard's prompt")

-- Reuse a formerly locked button for an ordinary slot.
executionTainted = true
lockedButton:Initialize(ContainerFrameCombinedBags, 1, 2)
executionTainted = false
lockedButton:OnClick()
assert(#usedItems == previousUses + 1 and usedItems[#usedItems].bag == 1, "reused button can use its new item")
print("bag_item_use_taint_test passed")
