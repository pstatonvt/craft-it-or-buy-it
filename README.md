![Craft It or Buy It](assets/banner.png)

For every recipe you know, Craft It or Buy It tells you whether it's cheaper to buy the
ingredients and craft the item yourself, or to buy the finished item on the auction house.
It uses the prices Auctionator has already scanned. Made for WoW Forever.

## Features

- **One window for all your professions.** Tabs appear on their own from your skill list.
  Open each profession window once and the addon remembers its recipes for that character.
- **A verdict for every recipe:** *Craft, +2g 40s*, *Buy, +85s*, *About even*, or why it
  can't tell. Sort by verdict, name, crafting cost or buying price.
- **Only things you can actually buy are compared.** Items that are soulbound when made,
  and enchants, are "craft only" and hidden unless you ask for them. A recipe that needs a
  soulbound ingredient you don't have says so. A missing price is named, not guessed.
- **Smarter costs.** If you can make an ingredient (bars, bolts of cloth) more cheaply than
  you can buy it, that's the price used, even when it comes from another of your
  professions. Recipes that make several items are priced per item.
- **Vendor ingredients count.** Thread, vials and the like are priced from vendors: learned
  when you open a merchant, or taken from Auctionator.
- **Details for each recipe:** every ingredient with its price and where that price comes
  from, warnings for old prices and thin supply, and an **Auctionator shopping list** for
  any amount. Ingredients you'd rather craft are broken down into theirs, vendor items are
  listed separately, and what you already have is subtracted.
- **Favorites.** Star the recipes you make often and they're always listed at the very
  top, whatever the sort, and even when a filter would hide them. Each character has
  its own favorites, and the minimap button's tooltip shows their current verdicts.
- Search, "Crafting wins only", "Hide grey", a minimap button, and an options page.

## Usage

- `/cibi` (or `/craftitorbuyit`) opens or closes the window.
- `/cibi list` prints the recipes most worth crafting right now.
- `/cibi options`, `/cibi status`, `/cibi minimap`, `/cibi reset`,
  `/cibi forget <profession|all>`, `/cibi help`.
- Click a recipe for its details. Shift-click a recipe or ingredient to link it in chat.
- Click the star on a recipe (or right-click the recipe) to make it a favorite.
- Minimap button: left-click opens the window, right-click opens options, drag to move it.

Options: price ingredients you can craft at the cheaper of crafting or buying them (on by
default); count ingredients you already have as free (off by default, because using them
means not selling them); count your bank; warn about thin supply; when a price counts as old.

## Installation

Unzip into `World of Warcraft\_forever_\Interface\AddOns\` so you have
`AddOns\CraftItOrBuyIt\CraftItOrBuyIt.toc`, then restart the game. Install Auctionator
and run a full scan at the auction house to get prices. Then open each of your profession
windows once.

## License

MIT

## Support

Enjoying it? [Buy me a coffee](https://buymeacoffee.com/pstaton)
