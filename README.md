![Craft It or Buy It](assets/banner.png)

For every recipe you know, Craft It or Buy It tells you whether it's cheaper to buy the
ingredients and craft the item yourself, or to buy the finished item on the auction house.
It also shows what sells for a profit and the cheapest way to level a profession. It uses
the prices Auctionator has already scanned. Made for WoW Forever.

## Features

- **One window for all your professions.** Tabs appear on their own from your skill list.
  Open each profession window once and the addon remembers its recipes for that character.
- **Three ways to look at your recipes**, switched at the top of the window:
  - **Craft vs Buy:** a verdict for every recipe: *Craft, +2g 40s*, *Buy, +85s*,
    *About even*, or why it can't tell.
  - **Profit:** what each item sells for after the auction house's 5% cut, minus what it
    costs to craft, best first.
  - **Leveling:** recipes that still give skill points, sorted by what a point costs on
    average (orange always gives a point, yellow about 75% of the time, green about 25%).
- **Only things you can actually buy are compared.** Items that are soulbound when made,
  and enchants, are "craft only" and hidden unless you ask for them. A recipe that needs a
  soulbound ingredient you don't have says so. A missing price is named, not guessed.
- **Smarter costs.** If you can make an ingredient (bars, bolts of cloth) more cheaply than
  you can buy it, that's the price used, even when it comes from another of your
  professions. Recipes that make several items are priced per item.
- **Vendor ingredients count.** Thread, vials and the like are priced from vendors: learned
  when you open a merchant, or taken from Auctionator.
- **Details for each recipe:** every ingredient with its price and where that price comes
  from, the sale price and profit, the skill-up chance, cooldowns, how many you can make
  from your bags right now, and which of your other characters also know it.
- **Shopping lists and a basket.** Make an **Auctionator shopping list** for any amount of
  one recipe, or add several recipes to the basket and make one list for all of them.
  Ingredients you'd rather craft are broken down into theirs, vendor items are listed in
  chat, and what you already have is subtracted.
- **On item tooltips.** Hover anything you (or one of your characters) can craft to see
  its crafting cost, its price, and which is cheaper.
- **On the profession window.** A "Craft or Buy?" button opens the addon on the recipe you
  have selected there.
- **Your other characters.** Pick any character you've opened profession windows on to see
  their recipes, priced with today's prices.
- **Favorites.** Star the recipes you make often and they're always listed at the very
  top, whatever the sort, and even when a filter would hide them. Favorites can be per
  character or shared by all of them. The minimap button's tooltip shows their verdicts.
- Search, filters ("Crafting wins only", "Profitable only", "Skip green", "Hide grey",
  "Favorites only"), a resizable list, window scale, a minimap button, and an options page.
- Prices from TradeSkillMaster are used when Auctionator isn't installed.

## Usage

- `/cibi` (or `/craftitorbuyit`) opens or closes the window.
- `/cibi list` prints the recipes most worth crafting instead of buying right now.
- `/cibi profit` prints the recipes that make the most when sold.
- `/cibi level` prints the cheapest skill points.
- `/cibi basket` makes the shopping list for everything in the basket.
- `/cibi options`, `/cibi status`, `/cibi minimap`, `/cibi reset`,
  `/cibi forget <profession|all>`, `/cibi help`.
- Click a recipe for its details. Shift-click a recipe or ingredient to link it in chat.
- Click the star on a recipe (or right-click the recipe) to make it a favorite.
- Minimap button: left-click opens the window, right-click opens options, drag to move it.

Options: price ingredients you can craft at the cheaper of crafting or buying them (on by
default); count ingredients you already have as free (off by default, because using them
means not selling them); count your bank; warn about thin supply; when a price counts as
old; the tooltip line (and whether it shows in combat); the profession-window button;
shared favorites; how many rows the list shows; window scale.

## Installation

Unzip into `World of Warcraft\_forever_\Interface\AddOns\` so you have
`AddOns\CraftItOrBuyIt\CraftItOrBuyIt.toc`, then restart the game. Install Auctionator
and run a full scan at the auction house to get prices. Then open each of your profession
windows once.

## License

MIT

## Support

Enjoying it? [Buy me a coffee](https://buymeacoffee.com/pstaton)
