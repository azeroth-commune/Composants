-- Composants, « acheter ou fabriquer » : pour un objet et une quantité, le moins cher entre l'acheter (marchand
-- ou hôtel des ventes) et le fabriquer, en redescendant dans les composants (barre de fer -> minerai de fer).
-- Les données : les questions du socle Azeroth Commune (Donnees.lua). Par défaut seules les recettes connues d'un de tes
-- persos comptent ; l'option « recettes pas apprises » ajoute celles vues mais pas apprises.
-- Les prix de l'HV suivent les paliers du dernier scan : 20 barres coûtent les moins chères, puis les suivantes.
local _, ns = ...

local MAX_DEPTH = 10 -- garde-fou ; les boucles (A fait B fait A) sont coupées par path


-- Prix d'achat (marchand ou HV palier par palier) : la question du socle (AzerothCommune.PrixAchat, gardée le temps d'une
-- image), la même que pour la caution et le Journal du Négoce.
local lib = AzerothCommune

-- Les recettes connues de l'un de mes personnages : { [clé] = true }.
local function knownRecipes()
  local known = {}
  for _, p in ipairs(lib.Personnages()) do
    for key in pairs(ns.connuesDe(p.guid)) do known[key] = true end
  end
  return known
end

-- Choix entre recettes équivalentes (plusieurs recettes fabriquent l'objet d'une case qu'on décompose), règle fixe (#46) :
--   1. une recette en boucle est écartée (voir enBoucle) : on achète la case, ou on la décompose avec une autre recette ;
--   2. la moins chère l'emporte ;
--   3. à coût égal ou inconnu : la recette connue d'un personnage, puis le plus petit identifiant de recette.
-- Les recettes d'un objet sont donc essayées dans l'ordre 3 (connues d'abord, puis par identifiant) et une suivante ne
-- prend la place que si elle est strictement moins chère : le même projet donne le même arbre, quel que soit l'ordre de
-- la base des recettes (avant, celui de pairs, qui change avec la taille de la base).
local function avant(a, b)
  if (a.known or false) ~= (b.known or false) then return a.known or false end
  local ta, tb = type(a.key), type(b.key)
  if ta ~= tb then return ta == "number" end -- identifiants numériques (sortID) d'abord, puis les clés texte
  return a.key < b.key
end

local function memesCles(a, b)
  for k in pairs(a) do if not b[k] then return false end end
  for k in pairs(b) do if not a[k] then return false end end
  return true
end

-- Les recettes par objet fabriqué, gardées d'un calcul à l'autre (#52 : refaites à chaque ligne, elles prenaient les trois quarts
-- du temps) tant que la base du socle est la même table (il en rend une neuve à chaque relevé qui la change) et que mes
-- personnages connaissent les mêmes recettes. index = { base, known, by, boucle = { [recettes pas apprises permises] = memo } }.
local index
local function recipesByOutput(known)
  local base = AzerothCommune.BaseDesRecettes() -- nil : vide
  if index and base and index.base == base and memesCles(index.known, known) then return index end
  local by = {}
  for key, r in pairs(base or {}) do
    if r.output and r.reagents and #r.reagents > 0 then
      by[r.output] = by[r.output] or {}
      table.insert(by[r.output], { key = key, r = r, known = known[key] })
    end
  end
  for _, recs in pairs(by) do table.sort(recs, avant) end
  index = { base = base, known = known, by = by, boucle = { [true] = {}, [false] = {} } }
  return index
end

-- Une recette est en boucle quand elle fabrique l'objet d'une case à partir d'un objet que cette case sert elle-même à
-- fabriquer, directement ou non, par les recettes que le calcul peut prendre (Vie → Terre quand Terre → Vie existe ; le
-- tour Air → Feu → Terre → Eau → Air) : la décomposer ne ferait que racheter plus bas ce qu'on fabrique. Elle n'est
-- reprise que sur un choix de case « décomposer ». Mémorisé avec les recettes (ctx.boucle, recipesByOutput).
local function enBoucle(ctx, rec, id)
  ctx.boucle = ctx.boucle or {}
  if ctx.boucle[rec] == nil then
    local vu = {}
    local function faitDe(x) -- x se fabrique-t-il à partir de id ?
      if x == id then return true end
      if vu[x] then return false end
      vu[x] = true
      for _, r in ipairs(ctx.by[x] or {}) do
        if r.known or ctx.unlearned then
          for _, rg in ipairs(r.r.reagents) do
            if rg.id and faitDe(rg.id) then return true end
          end
        end
      end
      return false
    end
    local b = false
    for _, rg in ipairs(rec.r.reagents) do b = b or (rg.id ~= nil and faitDe(rg.id)) end
    ctx.boucle[rec] = b
  end
  return ctx.boucle[rec]
end

-- Stock déductible : stock[itemID] = { sacs, courrier, banque, autres persos }. Partagé par tout l'arbre : un minerai
-- pris pour une branche n'est plus disponible pour une autre.
local function take(stock, id, qty)
  local used, p = { 0, 0, 0, 0 }, stock and stock[id]
  if p then
    for i = 1, 4 do
      local n = math.min(qty, p[i])
      used[i], p[i], qty = n, p[i] - n, qty - n
    end
  end
  return used, qty
end

local function copyStock(s)
  if not s then return nil end
  local c = {}
  for id, p in pairs(s) do c[id] = { p[1], p[2], p[3], p[4] } end
  return c
end

-- Le plan le moins cher pour qty objets id :
--   { id, qty, have = { sacs, courrier, banque, persos }, need = ce qu'il reste à obtenir, cost (de need),
--     how = "stock"|"marchand"|"HV"|"fabriquer"|nil, recipe, crafts, parts, buy = coût d'achat de need }
-- cost = nil : ni prix ni recette. Chaque recette essayée travaille sur sa propre copie du stock ;
-- celle de la meilleure option est gardée. craftable = une recette existe (le « + » de la fenêtre).
-- ctx.force[itemID] = "fabriquer" | "acheter" : le choix de case du projet l'emporte sur les prix.
local plan
-- Les composants de crafts fabrications de la recette rec : leur coût, leurs plans, et s'il en manque un (ni prix ni
-- recette, ou coût incomplet).
local function composants(rec, crafts, ctx, depth, path)
  local total, parts, missing = 0, {}, false
  for _, rg in ipairs(rec.r.reagents) do
    local p = rg.id and plan(rg.id, rg.qty * crafts, ctx, depth + 1, path)
    if p then
      total = total + (p.cost or 0)
      parts[#parts + 1] = p
    end
    if not p or not p.cost or p.incomplete then missing = true end
  end
  return total, parts, missing
end

function plan(id, qty, ctx, depth, path)
  -- Une case retirée de l'arbre par celui qui le demande (un apport, l'emplacement du bloc) : elle et tout ce qu'il y
  -- a dessous sortent du calcul.
  if depth > 0 and ctx.apports and ctx.apports[id] then
    return { id = id, qty = qty, have = { 0, 0, 0, 0 }, need = 0, cost = 0, how = "apport" }
  end
  -- « + » sur un objet qu'on a déjà : on le fabrique quand même, sans puiser dans le stock (pour voir son arbre).
  local canCraft = ctx.by[id] and depth < MAX_DEPTH and not path[id]
  local have, need
  if canCraft and ctx.force and ctx.force[id] == "fabriquer" then have, need = { 0, 0, 0, 0 }, qty
  else have, need = take(ctx.stock, id, qty) end
  local node = { id = id, qty = qty, have = have, need = need }
  if need == 0 then node.cost, node.how, node.craftable = 0, "stock", canCraft or nil return node end
  local cost, how, partial = lib.PrixAchat(id, need)
  node.cost, node.how, node.partial, node.buy = cost, how, partial, cost
  if depth >= MAX_DEPTH or path[id] or not ctx.by[id] then return node end
  node.craftable = true
  local force = ctx.force and ctx.force[id]
  if force == "acheter" then return node end
  if force == "fabriquer" then node.cost, node.how, node.partial = nil, nil, nil end -- l'achat ne compte plus
  path[id] = true
  local base, keep = ctx.stock, ctx.stock
  -- Le calcul automatique ne prend que les recettes connues (sauf option « recettes pas apprises ») et hors boucle ; le
  -- « + » existe dès qu'une recette existe, et un choix de case « décomposer » essaie aussi celles que personne n'a
  -- apprises (en rouge) et celles en boucle. Ordre d'essai et départage : voir « Choix entre recettes équivalentes ».
  local recs = {}
  for _, rec in ipairs(ctx.by[id]) do
    if force == "fabriquer" or (rec.known or ctx.unlearned) and not enBoucle(ctx, rec, id) then recs[#recs + 1] = rec end
  end
  for _, rec in ipairs(recs) do
    local per = math.max(1, rec.r.made_min or 1)
    local crafts = math.ceil(need / per)
    ctx.stock = copyStock(base)
    local total, parts, missing = composants(rec, crafts, ctx, depth, path)
    -- Une recette complète l'emporte si elle est moins chère ; une recette où un composant n'a ni prix ni recette
    -- n'est gardée que faute de mieux (coût « incomplet »), pour voir l'arbre quand même.
    local better = not missing and (not node.cost or node.incomplete or total < node.cost)
    if better or (missing and not node.cost) then
      node.cost, node.how, node.recipe, node.known, node.crafts, node.parts = total, "fabriquer", rec.r, rec.known, crafts, parts
      node.recipeKey = rec.key
      node.partial, node.incomplete, keep = nil, missing or nil, ctx.stock
    end
  end
  ctx.stock = keep
  path[id] = nil
  return node
end
ns.plan = plan

-- Une fabrication (ligne « recette × nombre de fois », CONTEXT.md) : sa case racine est toujours fabriquée avec cette
-- recette, fois fois ; ni stock pris, ni achat, ni choix de case. Une recette sans objet produit (un enchantement) : id = nil,
-- seuls ses composants comptent (Projet.lua n'en fait pas de case). Une recette absente de la base : coût incomplet.
local function fabrication(key, fois, ctx)
  local r = ns.recipes()[key]
  local rec = { key = key, r = r or { reagents = {} }, known = ctx.known[key] }
  local id = rec.r.output
  local total, parts, missing = 0, {}, false -- toutes faites (fois = 0, Projet.lua) : plus de composants
  if fois > 0 then total, parts, missing = composants(rec, fois, ctx, 0, id and { [id] = true } or {}) end
  local qty = fois * math.max(1, rec.r.made_min or 1)
  return { id = id, qty = qty, have = { 0, 0, 0, 0 }, need = qty, cost = total, how = "fabriquer", recipe = rec.r, recipeKey = key,
    known = rec.known, crafts = fois, parts = parts, incomplete = (missing or not r) or nil, craftable = true, fabrication = true }
end

local function shopping(p, out)
  if p.how == "fabriquer" then
    for _, part in ipairs(p.parts) do shopping(part, out) end
  elseif p.need > 0 then
    out[p.id] = out[p.id] or { qty = 0, cost = 0, how = p.how }
    out[p.id].qty = out[p.id].qty + p.need
    out[p.id].cost = out[p.id].cost + (p.cost or 0)
  end
  return out
end
ns.shopping = shopping

-- Le stock selon les options : mes sacs (lus à l'instant) et mon courrier (dernier passage à la boîte ; « Déduire mes
-- sacs »), ma banque (dernier passage), mes autres persos (relevés par le socle, courrier compris) : l'Inventaire du socle.
local function buildStock(opts)
  if not (opts.bags or opts.bank or opts.alts) then return nil end
  local stock = {}
  local function add(inv, lieu, pool)
    for id, o in pairs(inv or {}) do
      if o[lieu] > 0 then
        stock[id] = stock[id] or { 0, 0, 0, 0 }
        stock[id][pool] = stock[id][pool] + o[lieu]
      end
    end
  end
  local me, inv = UnitGUID("player"), lib.Inventaire()
  if opts.bags then add(inv, "sacs", 1); add(inv, "courrier", 2) end
  if opts.bank then add(inv, "banque", 3) end
  if opts.alts then
    for _, p in ipairs(lib.Personnages()) do
      if p.guid ~= me then
        local autre = lib.Inventaire(p.guid)
        add(autre, "sacs", 4); add(autre, "banque", 4); add(autre, "courrier", 4)
      end
    end
  end
  return stock
end

-- Calcul complet d'une ligne l d'un projet (Projet.lua) : un objet { id, qty } ou une fabrication { recette, fois }, avec
-- ses choix de case et les cases retirées (apports). stock : celui laissé par la ligne précédente (nil = le construire) ; il
-- est renvoyé pour la suivante.
function ns.craftPlan(l, opts, stock, apports, choix)
  local known = knownRecipes()
  local ix = recipesByOutput(known)
  local ctx = { by = ix.by, boucle = ix.boucle[opts.unlearned and true or false], known = known, unlearned = opts.unlearned, stock = stock or buildStock(opts),
    force = choix, apports = apports }
  local node = l.recette and fabrication(l.recette, l.fois, ctx) or plan(l.id, l.qty, ctx, 0, {})
  return node, ctx.stock
end
