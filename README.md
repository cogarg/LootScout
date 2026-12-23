# LootScout

A loot filter addon for the [Hour of Twilight](https://houroftwilight.net) private server (WoW 3.3.5a).

You write rules for the items you care about. When you loot one that matches, LootScout alerts you and highlights it in your bags.

## Features

- **Alerts** with a pop-up, a chat message and a sound, set per rule.
- **Bag and bank highlights** in each rule's own colour. They work in the stock bags, Bagnon, ElvUI and TBag.
- **Rules** that can combine any of these:
  - Rarity and item level
  - Type: armor, weapons and jewelry, down to the slot or weapon type
  - Armor material: cloth, leather, mail or plate
  - Catalyst, such as Skirmisher or Physician
  - Stats, with a lowest value, a lowest roll % or both
  - How many of those stats must match: all of them, a number you choose, or as many as each item has room for
  - Weapon speed, as a range
  - Stats to exclude
  - Words in the item's name or tooltip
  - Looks: ones missing from your transmog collection, or ones matching a particular item

## Installation

1. Download `LootScout-<version>.zip` from the [latest release](https://github.com/cogarg/LootScout/releases/latest). Skip the "Source code" files, because their folder has the wrong name for the game.
2. Unpack it into `Interface/AddOns` in your Hour of Twilight folder, so that you have `Interface/AddOns/LootScout/LootScout.toc`.
3. Restart the game completely. After an update, `/reload` isn't always enough, because the game may not see new files until it restarts.
4. Make sure LootScout is ticked in the AddOns list on the character screen.

## Getting started

1. Click the spyglass on the minimap, or type `/lootscout`.
2. Click **New**, or pick one of the two example rules and turn it on. The examples start switched off.
3. Choose what the item must have. The bottom of the window shows how many items in your bags match.
4. Click **Test alert** to see what the alert looks like.

An item must pass everything a rule asks for. Within one choice, such as rarity or catalyst, any ticked option is enough. If an item matches several rules, the highest one in the list is used.

| Command | What it does |
| --- | --- |
| `/lootscout` | Opens or closes your rules |
| `/lootscout test` | Shows a sample alert |
| `/lootscout move` | Lets you move the alerts |

You can drag the minimap button around the minimap, or hide it in **Settings > AddOns > LootScout**.

## Good to know

**Roll %** is where a stat falls in the range you see when you hold Alt. If a stat can roll 10 to 20, then 10 is 0%, 15 is 50% and 20 is 100%. The bonus shown in green next to a stat isn't counted as part of the roll.

**Only count stats the item can have** is for rules with several stats. Items roll a set number of stats: armor, necks and rings get 2 primaries (Strength, Agility, Intellect, Spirit, Stamina) plus up to 3 other stats depending on rarity, while trinkets get 1 primary. With this ticked, an item needs as many of your listed primaries as it has, and as many of your listed other stats as it has, so a common item isn't left out for missing stats it could never have. At least one listed stat must match. Armor, weapon speed and DPS are always needed when you list them. A gem socket only counts against the rule if you list it.

**Catalysts** are learned from the server. The first time you log in, LootScout asks about a sample of items for about a minute, so the list fills up gradually.

**Armor material** only applies to armor that has one. Jewelry, weapons and cloaks match if you tick their type, whatever material you picked. The game counts every cloak as cloth.

**Excluded stats** need company. A rule with only excluded stats matches nothing, because it would otherwise flag almost everything.

**Looks** can be added in three ways: drop an item on the box, shift-click an item, or type the item number of an original WotLK item (for example `49623` for Shadowmourne). You can also paste its Wowhead address. Items with the same model and textures count as the same look, but colour variants don't.

**Bag addons:** use the versions of Bagnon, ElvUI and TBag from the Hour of Twilight launcher, as those are the ones LootScout is made for. Items in the Account Bank window aren't highlighted.

## License

[MIT](LICENSE)
