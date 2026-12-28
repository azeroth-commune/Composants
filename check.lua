-- Vérification hors jeu (non chargée par la TOC) : luajit Composants/check.lua, depuis le dossier des add-ons.
-- Juste assez de l'API WoW pour le calcul. Le socle Azeroth Commune est chargé avant, comme dans le jeu, par son adapter de
-- test (AzerothCommune/tests/adaptateur/socle.lua, #128) : les données relevées lui sont données en forme des réponses de
-- ses questions (AC.remplir, qui remet d'abord le socle à neuf), jamais écrites dans ses SavedVariables. Rien de relevé n'est
-- écrit dans ComposantsDB (ADR 0002 de l'atelier). Handshake n'est pas chargé : Composants sert seul (ses tests avec
-- Composants sont dans Handshake/check.lua).
local noop = function() end
C_Timer = { After = noop, NewTicker = function() return { Cancel = noop } end }
C_Item = { GetItemInfo = noop, GetItemIconByID = noop, GetItemCount = function() return 0 end }
-- Un perso est rangé sous son GUID ; son numéro de serveur est le royaume du socle.
UnitGUID = function(u) if u == "player" then return "Player-6942-0000000E" end end
UnitName = function() return "Moi", "Dupont" end
local AC = dofile("AzerothCommune/tests/adaptateur/socle.lua")
ComposantsDB = nil
-- Rien de relevé dans les SavedVariables de Composants : seulement ses données propres.
local RELEVES = { "recipes", "chars", "items", "market" }
local function aucunReleve(quand)
  for _, k in ipairs(RELEVES) do assert((ComposantsDB or {})[k] == nil, quand .. " : relevé « " .. k .. " » écrit dans ComposantsDB") end
end
-- Les rappels d'achat à l'HV que Composants demande au socle (QuandAchatHV), pour les appeler comme le fait son relevé.
local rappelsAchat, quandAchatHV = {}, AzerothCommune.QuandAchatHV
AzerothCommune.QuandAchatHV = function(self, fn) rappelsAchat[#rappelsAchat + 1] = fn return quandAchatHV(self, fn) end
local ns = {}
local TOC = io.open("Composants/Composants.toc"):read("*a")
for f in TOC:gmatch("([%w_]+)%.lua") do assert(loadfile("Composants/" .. f .. ".lua"))("Composants", ns) end
AzerothCommune.QuandAchatHV = quandAchatHV
assert(Handshake == nil and Composants, "Composants chargé seul, son global posé")
local commune = AzerothCommune
assert(ns.newWindow == commune.Fenetre and ns.money == commune.Argent, "fenêtres et montants : ceux du socle")
-- Un ensemble de clés (les recettes connues d'un métier, réponse de Metiers) : { [clé] = true }.
local function ens(t) local s = {} for _, k in ipairs(t) do s[k] = true end return s end

-- Acheter ou fabriquer : 20 barres de fer, barre à l'HV plus chère que son minerai fondu. Les prix d'achat : la question du
-- socle (PrixAchat), d'après les cours et les marchands donnés à l'adapter.
local market = {
  [3575] = { min = 300, qty = 50, tiers = { { price = 300, qty = 10 }, { price = 310, qty = 40 } } }, -- barre
  [2772] = { min = 270, qty = 15, tiers = { { price = 270, qty = 15 } } },                            -- minerai : 15 seulement
}
AC.remplir({ cours = market, marchands = { [2880] = 90 } })
assert(commune.PrixAchat(3575, 20) == 10 * 300 + 10 * 310, "achat palier par palier")
local ore, how, partial = commune.PrixAchat(2772, 20)
assert(ore == 20 * 270 and how == "HV" and partial, "pas assez en vente : le reste au dernier prix, signalé")
assert(select(2, commune.PrixAchat(2880, 2)) == "marchand")
local by = { [3575] = { { key = 3307, known = true, r = { name = "Fonte du fer", made_min = 1, reagents = { { id = 2772, qty = 1 } } } } } }
local p = ns.plan(3575, 20, { by = by }, 0, {})
assert(p.how == "fabriquer" and p.cost == 5400 and p.buy == 6100 and p.parts[1].qty == 20, "fondre est moins cher")
local list = ns.shopping(p, {})
assert(list[2772].qty == 20 and not list[3575], "liste de courses : le minerai, pas la barre")
market[2772].tiers[1].price = 400 -- minerai devenu cher : on achète la barre
AC.remplir({ cours = market })
assert(ns.plan(3575, 20, { by = by }, 0, {}).how == "HV")
-- Recette que personne n'a apprise : pas prise par le calcul, mais le « + » existe et la force.
local byU = { [3575] = { { key = 3307, known = false, r = by[3575][1].r } } }
local pu = ns.plan(3575, 20, { by = byU }, 0, {})
assert(pu.how == "HV" and pu.craftable, "recette pas apprise : achetée, mais « + » possible")
pu = ns.plan(3575, 20, { by = byU, force = { [3575] = "fabriquer" } }, 0, {})
assert(pu.how == "fabriquer" and pu.known == false, "« + » : décomposé avec la recette pas apprise")
-- Déjà en stock : « + » possible, et forcé il fabrique au lieu de prendre le stock.
local ps = ns.plan(3575, 1, { by = by, stock = { [3575] = { 1, 0, 0, 0 } } }, 0, {})
assert(ps.how == "stock" and ps.craftable, "en stock : « + » possible")
ps = ns.plan(3575, 1, { by = by, stock = { [3575] = { 1, 0, 0, 0 } }, force = { [3575] = "fabriquer" } }, 0, {})
assert(ps.how == "fabriquer" and ps.have[1] == 0 and ps.parts[1].id == 2772, "forcé : fabriqué, stock non pris")
print("Composants : acheter ou fabriquer OK")

-- Stock partagé entre deux lignes (seam interne ns.plan).
market[2772].tiers[1].price = 270
AC.remplir({ cours = market })
local stock = { [2772] = { 15, 0, 5, 0 }, [3575] = { 4, 0, 0, 0 } } -- 20 minerais (15 sacs + 5 banque), 4 barres en sac
local ctx = { by = by, stock = stock }
local a = ns.plan(3575, 10, ctx, 0, {})  -- 1re ligne : 4 barres en stock, 6 à fondre avec 6 minerais du sac
assert(a.have[1] == 4 and a.need == 6 and a.how == "fabriquer" and a.cost == 0, "barres du sac puis minerai du sac : gratuit")
local b = ns.plan(3575, 20, ctx, 0, {})  -- 2e ligne : plus de barres ; 14 minerais restants (9 sac + 5 banque), 6 à acheter
assert(b.have[1] == 0 and b.parts[1].have[1] == 9 and b.parts[1].have[3] == 5 and b.parts[1].need == 6, "stock partagé")
assert(b.cost == 6 * 270)

-- Les cases d'un projet (Projet.lua) : une par objet, le même stock pour toutes ses lignes. Les données sont celles que
-- Composants lit (par le socle) : HV, recettes, persos ; mes sacs et ma banque.
local MOI = UnitGUID("player")
local TOUT = { unlearned = true } -- options de calcul : toutes les recettes, aucun stock
-- Les données, en forme des réponses des questions du socle (AC.remplir) : d.hv = les cours ({ [id] = { min, qty, tiers } }),
-- d.sacs / d.banque / d.courrier = { [id] = nombre } de mon perso ; d.recettes, d.personnages, d.metiers, d.inventaires (des
-- autres persos), d.marchands, d.objets : tels quels.
local function donnees(d)
  local mien = {}
  for lieu, t in pairs({ sacs = d.sacs, banque = d.banque, courrier = d.courrier }) do
    for id, n in pairs(t) do
      mien[id] = mien[id] or {}
      mien[id][lieu] = n
    end
  end
  local inventaires = { [MOI] = mien }
  for guid, inv in pairs(d.inventaires or {}) do inventaires[guid] = inv end
  AC.remplir({ cours = d.hv, scan = d.scan or "test", recettes = d.recettes, inventaires = inventaires, personnages = d.personnages,
    metiers = d.metiers, marchands = d.marchands, objets = d.objets })
end
donnees({ hv = market, recettes = { [3307] = { name = "Fonte du fer", output = 3575, reagents = { { id = 2772, qty = 1 } } } },
  sacs = { [2772] = 15, [3575] = 4 }, banque = { [2772] = 5 } })
local fer = ns.nouveauProjet({ lines = { { id = 3575, qty = 10 }, { id = 3575, qty = 20 } } })
local arbre = ns.projetArbre(fer, { bags = true, bank = true, unlearned = true })
local t1, ore = arbre.caseDe.T1, arbre.caseDe.I2772
assert(t1.have[1] == 4 and t1.made == 6 and arbre.caseDe.T2.made == 20, "barres : 4 du sac, le reste à fondre")
assert(ore.qty == 26 and ore.need == 6 and ore.have[1] == 15 and ore.have[3] == 5 and #ore.parents == 2, "minerai : une case pour les deux lignes")
-- Une case retirée de l'arbre (Handshake : l'apport d'une commande) : la case entière, le projet n'en garde rien.
arbre = ns.projetArbre(fer, { bags = true, bank = true, unlearned = true }, { [2772] = true })
assert(arbre.caseDe.I2772.apport == 26 and arbre.caseDe.I2772.need == 0 and not fer.apports, "minerai apporté : la case entière")
print("Composants : cases d'un projet, stock partagé OK")

-- Valeur à l'HV (CONTEXT.md) : les objets du projet au prix le plus bas de l'HV × leur quantité ; ce que ça rapporte = la
-- valeur, moins la part de l'HV (5 %) et le dépôt d'une annonce de 8 h (Depot du socle : son taux, 20 % sans mesure, × revente
-- au marchand, compté comme perdu), moins le coût. La revente au marchand : celle du jeu (son cache).
local getItemInfo = C_Item.GetItemInfo
C_Item.GetItemInfo = function(id) if id == 3575 then return "Barre de fer", nil, nil, nil, nil, nil, nil, nil, nil, nil, 100 end end
arbre = ns.projetArbre(fer, TOUT) -- 30 barres fondues : 30 minerais à 270 = 8 100
assert(arbre.total == 8100 and not arbre.incomplete, "coût des 30 barres")
assert(arbre.valeur == 30 * 300, "valeur : 30 barres au prix le plus bas de l'HV")
-- 9 000 − 5 % = 8 550 ; dépôt 100 × 0,2 × 10 = 200 et × 20 = 400 ; 8 550 − 600 − 8 100 = −150
assert(arbre.rapporte == -150, "rapporte : " .. tostring(arbre.rapporte))
-- Ce que l'arbre prend au courrier se serait vendu, comme le reste du stock (#44) : le même « rapporte » que pris aux sacs.
local recettesFer = { [3307] = { name = "Fonte du fer", output = 3575, reagents = { { id = 2772, qty = 1 } } } }
local parSacs = ns.projetArbre(fer, { bags = true, unlearned = true }).rapporte
donnees({ hv = market, recettes = recettesFer, courrier = { [2772] = 15, [3575] = 4 }, banque = { [2772] = 5 } })
local parCourrier = ns.projetArbre(fer, { bags = true, unlearned = true }).rapporte
assert(parSacs and parSacs ~= arbre.rapporte and parCourrier == parSacs, "valeur à l'HV : le courrier pris compte comme les sacs : " .. tostring(parCourrier) .. " / " .. tostring(parSacs))
-- Coût incomplet (un composant sans prix ni recette) : la valeur seule, rien de rapporté.
donnees({ hv = { [3575] = market[3575] }, recettes = { [3307] = { name = "Fonte du fer", output = 3575, reagents = { { id = 2772, qty = 1 } } } } })
local inc = ns.nouveauProjet({ lines = { { id = 3575, qty = 1 } } })
ns.projetChoix(inc, 3575, "fabriquer") -- décomposée : le minerai n'a ni prix ni recette
inc = ns.projetArbre(inc, TOUT)
assert(inc.incomplete and inc.valeur == 300 and inc.rapporte == nil, "coût incomplet : valeur seule")
-- Un objet du projet sans prix à l'HV : ni valeur, ni rapporté (rien de faux).
local sans = ns.projetArbre(ns.nouveauProjet({ lines = { { id = 3575, qty = 1 }, { id = 2772, qty = 1 } } }), TOUT)
assert(sans.valeur == nil and sans.rapporte == nil, "un objet sans prix : rien")
C_Item.GetItemInfo = getItemInfo
donnees({ hv = market, recettes = { [3307] = { name = "Fonte du fer", output = 3575, reagents = { { id = 2772, qty = 1 } } } },
  sacs = { [2772] = 15, [3575] = 4 }, banque = { [2772] = 5 } })
print("Composants : valeur à l'HV et ce que ça rapporte OK")

-- Les Besoins (CONTEXT.md) : ceux d'un seul projet, qui compte le stock comme s'il était seul (rien de partagé entre
-- projets). Réuni = tout dans les sacs : la banque et les autres persos disent où le trouver, ils ne comptent pas.
do
  donnees({ hv = market, recettes = {}, sacs = { [3575] = 12 } })
  local OPT = { bags = true, bank = true }
  local function besoin(res, id) -- la ligne des Besoins de cet objet
    for _, r in ipairs((ns.orderNeeds(res))) do if r.id == id then return r end end
  end
  local pa = ns.nouveauProjet({ name = "A", lines = { { id = 3575, qty = 10 } } })
  local pb = ns.nouveauProjet({ name = "B", lines = { { id = 3575, qty = 10 } } })
  for _, p in ipairs({ pa, pb }) do
    local r = besoin(ns.besoinsArbre(p, OPT), 3575)
    assert(r.required == 10 and r.have[1] == 10 and r.need == 0, "les Besoins de " .. p.name .. " : tout le stock pour lui")
    assert(ns.toutReuni(p, OPT), p.name .. " : réuni")
  end
  -- À la banque seulement : rien à acheter (on sait où le trouver), mais pas réuni.
  donnees({ hv = market, recettes = {}, banque = { [3575] = 10 } })
  local r = besoin(ns.besoinsArbre(pa, OPT), 3575)
  assert(r.need == 0 and r.have[1] == 0 and r.have[3] == 10, "à la banque : où le trouver")
  assert(not ns.toutReuni(pa, OPT), "à la banque : pas réuni")
  -- Au courrier (CONTEXT.md) : une réserve comme la banque, entre les sacs et la banque ; rien à acheter, mais pas réuni.
  donnees({ hv = market, recettes = {}, courrier = { [3575] = 10 } })
  r = besoin(ns.besoinsArbre(pa, OPT), 3575)
  assert(r.need == 0 and r.have[1] == 0 and r.have[2] == 10 and r.have[3] == 0, "au courrier : où le trouver")
  assert(not ns.toutReuni(pa, OPT), "au courrier : pas réuni")
  -- Mon courrier suit « Déduire mes sacs » ; « Déduire ma banque » ne le touche pas ; les Besoins le comptent toujours.
  donnees({ hv = market, recettes = {}, courrier = { [3575] = 10 } })
  assert(ns.projetArbre(pa, { bags = true }).roots[1].have[2] == 10, "déduire mes sacs : le courrier est déduit")
  assert(ns.projetArbre(pa, { bank = true }).roots[1].need == 10, "déduire ma banque : le courrier n'est pas touché")
  assert(besoin(ns.besoinsArbre(pa, { bank = false }), 3575).have[2] == 10, "les Besoins comptent le courrier, options décochées")
  -- Le courrier d'un reroll compte dans « autres persos ».
  local ALT_COURRIER = "Player-6942-0000C0C0"
  donnees({ hv = market, recettes = {}, personnages = { [ALT_COURRIER] = { nom = "Alt Courrier" } },
    inventaires = { [ALT_COURRIER] = { [3575] = { courrier = 7 } } } })
  r = besoin(ns.besoinsArbre(pa, OPT), 3575)
  assert(r.have[2] == 0 and r.have[4] == 7 and r.need == 3, "courrier d'un autre perso : autres persos")
  -- Retiré de la boîte : le socle relit le courrier (MAIL_INBOX_UPDATE), l'objet est dans les sacs, compté une fois.
  donnees({ hv = market, recettes = {}, sacs = { [3575] = 10 } })
  r = besoin(ns.besoinsArbre(pa, OPT), 3575)
  assert(r.have[1] == 10 and r.have[2] == 0 and ns.toutReuni(pa, OPT), "retiré du courrier : dans les sacs, une seule fois")
  -- « Déduire mes sacs » décoché : pour réunir, les sacs comptent quand même.
  donnees({ hv = market, recettes = {}, sacs = { [3575] = 10 } })
  assert(ns.toutReuni(pa, { bags = false }), "les sacs comptent toujours pour réunir")
  assert(not ns.toutReuni(ns.nouveauProjet({ name = "vide" }), OPT), "un projet vide n'est pas réuni")
  -- Une recette à apprendre : pas réuni (il faut l'avoir pour fabriquer, comme les composants).
  local orderNeeds = ns.orderNeeds
  ns.orderNeeds = function(res) return (orderNeeds(res)), { { name = "Fonte du fer", product = 3575 } } end
  assert(not ns.toutReuni(pa, OPT), "une recette à apprendre : pas réuni")
  ns.orderNeeds = function(res) return (orderNeeds(res)), { { name = "Fonte du fer", product = 3575, item = 7990, enSac = true } } end
  assert(ns.toutReuni(pa, OPT), "son patron dans les sacs : réuni (elle s'apprend en Fabriquer)")
  ns.orderNeeds = orderNeeds
  -- Les anciennes SavedVariables : la liste ordonnée des Besoins est purgée.
  ComposantsDB.besoins = { pa.id, pb.id }
  assert(ns.db().besoins == nil, "la liste des Besoins d'avant : purgée")
end
print("Composants : Besoins d'un projet seul, réuni = dans les sacs OK")

-- La Récolte (CONTEXT.md, #18) et la liste d'achats d'Auctionator « Besoins (Composants) » : les lignes qui manquent
-- encore, sauf la Récolte et ce qu'un marchand vend ; repasser sur « Achat » ne demande que ce qui manque encore.
do
  local BARRE = { [3575] = { nom = "Barre de fer" } } -- son nom : la recherche exacte d'Auctionator
  donnees({ hv = market, recettes = {}, sacs = { [3575] = 3 }, objets = BARRE })
  local p = ns.nouveauProjet({ name = "Récolte", lines = { { id = 3575, qty = 10 } } })
  ns.ouvrirProjet(p.id) -- la liste d'Auctionator suit les Besoins du projet affiché
  local function achats() return ns.achatsHV((ns.orderNeeds(ns.besoinsArbre(p)))) end
  local a = achats()
  assert(#a == 1 and a[1].id == 3575 and a[1].qty == 7, "sans choix : à acheter, ce qui manque (10 − 3)")
  assert(not ns.estRecolte(3575))
  ns.basculerRecolte(3575)
  assert(ns.estRecolte(3575) and ComposantsDB.recolte[3575] == true and #achats() == 0, "Récolte : hors de la liste")
  donnees({ hv = market, recettes = {}, sacs = { [3575] = 6 }, objets = BARRE }) -- on en a récolté 3, on en a marre
  ns.basculerRecolte(3575)
  a = achats()
  assert(not ns.estRecolte(3575) and ComposantsDB.recolte[3575] == nil, "retour à l'achat : plus rien de noté")
  assert(#a == 1 and a[1].qty == 4, "de nouveau à acheter : seulement ce qui manque encore (10 − 6)")
  -- Ce qu'un marchand vend n'est pas dans la liste de l'HV ; une ligne complète non plus.
  assert(#ns.achatsHV({ { id = 1, need = 2, how = "marchand" }, { id = 2, need = 0, how = "HV" }, { id = 3, need = 5 } }) == 1)

  -- Auctionator : la liste est remplacée à l'ouverture de l'HV, recherche exacte par le nom, quantité qui manque.
  assert(ns.pousserAuctionator() == nil, "sans Auctionator : rien")
  local listes = {}
  Auctionator = { API = { v1 = {
    ConvertToSearchString = function(caller, t)
      assert(caller == "Composants" and t.isExact)
      return ('"%s";;0;0;0;0;0;0;0;0;;;;%d'):format(t.searchString, t.quantity)
    end,
    CreateShoppingList = function(caller, nom, termes) assert(caller == "Composants"); listes[nom] = termes end,
    GetShoppingListItems = function(_, nom) return assert(listes[nom], "pas de liste") end,
  } } }
  assert(ns.pousserAuctionator() == 1)
  local l = listes["Besoins (Composants)"]
  assert(#l == 1 and l[1] == '"Barre de fer";;0;0;0;0;0;0;0;0;;;;4', l[1])
  ns.basculerRecolte(3575) -- tout en Récolte : la liste existante est vidée
  assert(ns.pousserAuctionator() == 0 and #listes["Besoins (Composants)"] == 0, "liste vidée")
  listes = {}
  assert(ns.pousserAuctionator() == 0 and listes["Besoins (Composants)"] == nil, "pas de liste vide créée")
  -- En direct, HV ouvert : une modification faite dans Composants réécrit la liste, seulement si elle change.
  local ecritures, creer = 0, Auctionator.API.v1.CreateShoppingList
  Auctionator.API.v1.CreateShoppingList = function(...) ecritures = ecritures + 1; return creer(...) end
  ns.basculerRecolte(3575)
  assert(ecritures == 0, "HV fermé : rien d'écrit")
  AuctionHouseFrame = { IsShown = function() return true end }
  ns.basculerRecolte(3575) -- en Récolte : rien à acheter, pas de liste existante
  assert(ecritures == 0)
  ns.basculerRecolte(3575)
  assert(ecritures == 1 and listes["Besoins (Composants)"][1]:find(";4$"), "bascule HV ouvert : liste réécrite")
  ns.projetQuantite(p, 1, 12) -- « ce projet a changé » : 12 − 6
  assert(ecritures == 2 and listes["Besoins (Composants)"][1]:find(";6$"), listes["Besoins (Composants)"][1])
  ns.besoinsChanges() -- rien n'a changé : même liste
  assert(ecritures == 2, "même liste : pas réécrite")
  -- Un autre projet affiché : ses Besoins à lui ; le Brouillon n'entre dans aucuns Besoins.
  local autre = ns.nouveauProjet({ name = "Autre", lines = { { id = 3575, qty = 8 } } })
  ns.besoinsChanges()
  assert(ecritures == 3 and listes["Besoins (Composants)"][1]:find(";2$"), "l'autre projet : 8 − 6")
  autre.phase = "fini" -- un projet Fini ne fait plus rien acheter
  ns.besoinsChanges()
  assert(ecritures == 4 and #listes["Besoins (Composants)"] == 0, "un projet Fini : liste vide")
  ns.ouvrirBrouillon()
  ns.besoinsChanges()
  assert(ecritures == 4 and #listes["Besoins (Composants)"] == 0, "le Brouillon : liste vide")
  -- Un achat confirmé à l'HV (#45) : le socle l'ajoute au courrier puis appelle QuandAchatHV ; les Besoins se redessinent et
  -- la liste suit, seulement si elle change. Le vrai rappel, appelé comme le fait Achats.lua (courrier d'abord, rappel ensuite).
  ns.ouvrirProjet(p.id) -- 12 barres, 6 dans les sacs : 6 à acheter
  ns.besoinsChanges()
  local avant = ecritures
  assert(listes["Besoins (Composants)"][1]:find(";6$"), "avant l'achat : 6 à acheter")
  assert(#rappelsAchat >= 1, "Composants souscrit à QuandAchatHV")
  local courrier = {}
  local function achat(id, n)
    courrier[id] = (courrier[id] or 0) + n
    donnees({ hv = market, recettes = {}, sacs = { [3575] = 6 }, courrier = courrier, objets = BARRE }) -- le courrier a pris l'achat
    for _, fn in ipairs(rappelsAchat) do fn(id, n, 100 * n, MOI) end
  end
  achat(3575, 2)
  assert(ecritures == avant + 1 and listes["Besoins (Composants)"][1]:find(";4$"), "achat de 2 : la quantité baisse")
  achat(999, 5) -- hors Besoins : la liste ne change pas
  assert(ecritures == avant + 1, "achat hors Besoins : liste non réécrite")
  AuctionHouseFrame = nil
  achat(3575, 1) -- 3 à acheter : la liste aurait changé
  assert(ecritures == avant + 1, "HV fermé : rien d'écrit")
  AuctionHouseFrame = { IsShown = function() return true end }
  achat(3575, 3)
  assert(ecritures == avant + 2 and #listes["Besoins (Composants)"] == 0, "ligne couverte : elle sort de la liste")
  ns.ouvrirProjet(autre.id); ns.supprimerProjet()
  AuctionHouseFrame = nil
  Auctionator, ComposantsDB.recolte = nil, nil
end
print("Composants : Récolte et liste d'achats d'Auctionator OK")

-- Les phases (CONTEXT.md) : Préparer → Lancer → Réunir → (tout dans les sacs) Fabriquer → (plus rien à fabriquer) Fini ;
-- jamais de retour en arrière tout seul, Fini gardé. Le fil va à n'importe quelle phase. Tout changement de lignes ou de
-- choix de case (Tenir compris) remet en Préparer. Lancer le Brouillon en fait un projet en Réunir, le Brouillon se vide.
do
  local fonte = { [3307] = { name = "Fonte du fer", output = 3575, profession = "Minage", reagents = { { id = 2772, qty = 1 } } } }
  local function poser(d)
    d.hv, d.recettes, d.metiers = market, fonte, { [MOI] = { Minage = { rang = 75, connues = ens({ 3307 }) } } }
    donnees(d)
  end
  local vus = {}
  Composants.QuandChange(function(q, quoi) if quoi == "phase" then vus[#vus + 1] = ns.phase(q) end end)
  poser({ banque = { [2772] = 5 } })
  local p = Composants.NouveauProjet({ name = "Phases", lines = { { id = 3575, qty = 5 } } })
  assert(ns.phase(p) == "preparer" and p.phase == nil, "un projet naît en Préparer")
  assert(ns.lancer(p) == p and ns.phase(p) == "reunir", "Lancer : Réunir")
  ns.avancerPhase(p)
  assert(ns.phase(p) == "reunir", "le minerai à la banque : toujours Réunir")
  poser({ sacs = { [2772] = 5 } })
  assert(ns.avancerPhase(p) and ns.phase(p) == "fabriquer", "le minerai dans les sacs : Fabriquer tout seul")
  poser({ banque = { [2772] = 5 } })
  assert(not ns.avancerPhase(p) and ns.phase(p) == "fabriquer", "rangé à la banque : pas de retour en Réunir")
  poser({ sacs = { [3575] = 5 } })
  assert(ns.avancerPhase(p) and ns.phase(p) == "fini", "les barres fondues : Fini")
  poser({})
  ns.avancerPhase(p)
  assert(ns.phase(p) == "fini", "les barres vendues : Fini gardé")
  assert(table.concat(vus, ",") == "reunir,fabriquer,fini", "le signal « phase » : " .. table.concat(vus, ","))
  -- Le fil : n'importe quelle phase, dans tous les sens.
  for _, ph in ipairs({ "preparer", "fabriquer", "reunir", "preparer" }) do
    assert(ns.allerPhase(p, ph) == p and ns.phase(p) == ph, "le fil : " .. ph)
  end
  -- Tout changement de lignes ou de choix de case remet en Préparer ; un nom changé, non.
  local function lance() ns.lancer(p); assert(ns.phase(p) == "reunir") end
  lance(); Composants.Choix(p, 2772, "acheter"); assert(ns.phase(p) == "preparer", "un choix de case : Préparer")
  lance(); Composants.Quantite(p, 1, 6); assert(ns.phase(p) == "preparer", "une quantité : Préparer")
  lance(); Composants.Ajouter(p, 2772, 1); assert(ns.phase(p) == "preparer", "une ligne ajoutée : Préparer")
  lance(); Composants.Retirer(p, 2); assert(ns.phase(p) == "preparer", "une ligne retirée : Préparer")
  lance(); Composants.Renommer(p, "Phases bis"); assert(ns.phase(p) == "reunir", "renommé : la phase reste")
  ns.allerPhase(p, "fabriquer")
  Composants.Tenir(p, "tenu par le test", { { id = 3575, qty = 7 } })
  assert(ns.phase(p) == "preparer", "Tenir avec des lignes (une tranche recalculée) : Préparer")
  lance(); Composants.Tenir(p, nil); assert(ns.phase(p) == "reunir", "lâché sans changer ses lignes : la phase reste")
  Composants.Supprimer(p.id)
  -- Le Brouillon lancé : un vrai projet en Réunir, nommé d'après sa première ligne ; un Brouillon vide le remplace.
  poser({ objets = { [3575] = { nom = "Barre de fer" } } })
  local b = ns.brouillon()
  ns.viderBrouillon()
  assert(ns.lancer(b) == nil, "Brouillon vide : rien à lancer")
  ns.projetAjouter(b, 3575, 3); ns.projetAjouter(b, 2772, 2)
  ns.ouvrirBrouillon()
  local q = ns.lancer(b)
  assert(q and not ns.estBrouillon(q) and q.name == "Barre de fer" and ns.phase(q) == "reunir", "un vrai projet, en Réunir, nommé d'après sa 1re ligne")
  assert(#q.lines == 2 and #b.lines == 0 and ns.phase(b) == "preparer" and ns.projetCourant() == q, "le Brouillon vidé, le projet affiché")
  assert(ns.allerPhase(b, "reunir") == nil, "le fil sur un Brouillon vide : rien")
  Composants.Supprimer(q.id)
end
print("Composants : phases, Lancer, le fil, Réunir → Fabriquer tout seul, Fini gardé OK")

-- Recettes équivalentes (#46) : vrai-argent par le minage (10098) ou par la transmutation (11480), sans prix. Le choix ne
-- dépend pas de l'ordre de la base des recettes : personne ne les connaît → le plus petit identifiant ; un perso connaît la
-- transmutation → elle.
local function vraiArgent(ordre, al) -- al : Al connaît la transmutation
  local r = { [10098] = { name = "Fonte du vrai-argent", output = 6037, profession = "Minage", reagents = { { id = 7911, qty = 1 } } },
    [11480] = { name = "Transmutation de mithril en vrai-argent", output = 6037, profession = "Alchimie", reagents = { { id = 3860, qty = 1 } } } }
  local recettes = {}
  for _, k in ipairs(ordre) do recettes[k] = r[k] end
  local AL = "Player-6942-00000A1C"
  donnees({ hv = {}, recettes = recettes, personnages = al and { [AL] = { nom = "Al Dupont" } },
    metiers = al and { [AL] = { Alchimie = { rang = 225, connues = ens({ 11480 }) } } } })
  return ns.projetArbre(ns.nouveauProjet({ lines = { { id = 6037, qty = 2 } } }), TOUT).caseDe.T1.recipeKey
end
for _, ordre in ipairs({ { 10098, 11480 }, { 11480, 10098 } }) do
  assert(vraiArgent(ordre) == 10098, "personne ne connaît : le plus petit identifiant")
  assert(vraiArgent(ordre, true) == 11480,
    "la recette connue d'un perso d'abord")
end
-- Boucles de transmutation : Terre ↔ Vie, Eau ↔ Non-mort, et le tour Air → Feu → Terre → Eau → Air. Chaque recette
-- fabrique son essence à partir d'une essence qu'elle sert elle-même à fabriquer : toutes écartées, les essences
-- s'achètent. Une recette hors boucle reste prise (Terre à partir d'un cristal, qu'aucune essence ne fabrique).
local ESS = { terre = 7076, vie = 12803, eau = 7080, nonmort = 12808, air = 7082, feu = 7078 }
local function transmu(de, en) return { name = "Transmutation", output = ESS[en], profession = "Alchimie", reagents = { { id = ESS[de], qty = 1 } } } end
local transmus = { [17559] = transmu("air", "feu"), [17560] = transmu("feu", "terre"), [17561] = transmu("terre", "eau"),
  [17562] = transmu("eau", "air"), [17563] = transmu("nonmort", "eau"), [17564] = transmu("eau", "nonmort"),
  [17565] = transmu("vie", "terre"), [17566] = transmu("terre", "vie") }
donnees({ hv = {}, recettes = transmus })
local essences = ns.projetArbre(ns.nouveauProjet({ lines = { { id = ESS.terre, qty = 10 }, { id = ESS.eau, qty = 10 } } }), TOUT)
for _, n in ipairs(essences.cases) do assert(n.made == 0, "boucle de transmutation : " .. n.id .. " fabriquée") end
assert(essences.caseDe.T1.need == 10 and essences.caseDe.T2.need == 10, "les essences s'achètent")
transmus[20000] = { name = "Cristal en terre", output = ESS.terre, profession = "Alchimie", reagents = { { id = 7909, qty = 1 } } }
donnees({ hv = {}, recettes = transmus })
essences = ns.projetArbre(ns.nouveauProjet({ lines = { { id = ESS.terre, qty = 10 } } }), TOUT)
assert(essences.caseDe.T1.recipeKey == 20000 and essences.caseDe.I7909.need == 10, "hors boucle : décomposée")
local forcee = ns.nouveauProjet({ lines = { { id = ESS.vie, qty = 10 } } })
ns.projetChoix(forcee, ESS.vie, "fabriquer")
assert(ns.projetArbre(forcee, TOUT).caseDe.T1.recipeKey == 17566, "choix de case « décomposer » : la boucle reprise")
print("Composants : recettes équivalentes, choix stable, sans boucle OK")

-- Marteau (10 bronzes) et cuirasse (20 bronzes), bronze = cuivre + étain, ×2 par fonte. Forge : Bel 164 connaît le
-- marteau, pas la cuirasse ; minage : Alt 90.
local mk = { [2770] = { tiers = { { price = 10, qty = 999 } } }, [2771] = { tiers = { { price = 10, qty = 999 } } },
  [5500] = { tiers = { { price = 500, qty = 999 } } }, [2841] = { tiers = { { price = 100, qty = 999 } } },
  [5541] = { tiers = { { price = 99999, qty = 9 } } }, [2870] = { tiers = { { price = 99999, qty = 9 } } } }
local bronzeR = { name = "Fonte du bronze", output = 2841, made_min = 2, profession = "Minage", reagents = { { id = 2770, qty = 1 }, { id = 2771, qty = 1 } } }
local function blocsDonnees() -- (de nouveau après chaque changement des prix ou de la fonte : le socle en garde une copie)
  donnees({ hv = mk, recettes = {
    [1] = { name = "Marteau", output = 5541, profession = "Forge", level = 100, reagents = { { id = 2841, qty = 10 }, { id = 5500, qty = 1 } } },
    [2] = { name = "Cuirasse", output = 2870, profession = "Forge", reagents = { { id = 2841, qty = 20 }, { id = 5500, qty = 2 } } },
    [3] = bronzeR },
    personnages = { ["Player-6942-00000BE1"] = { nom = "Bel Dupont" }, ["Player-6942-00000A17"] = { nom = "Alt Dupont" } },
    metiers = { ["Player-6942-00000BE1"] = { Forge = { rang = 164, connues = ens({ 1 }) } },
      ["Player-6942-00000A17"] = { Minage = { rang = 90, connues = {} } } } })
end
blocsDonnees()
local function both(choix) -- un projet « marteau + cuirasse », avec ses choix de case
  local p = ns.nouveauProjet({ lines = { { id = 5541, qty = 1 }, { id = 2870, qty = 1 } } })
  for id, c in pairs(choix or {}) do ns.projetChoix(p, id, c) end
  return ns.projetArbre(p, TOUT)
end
local tree = both()
local bronze, pearl, copper = tree.caseDe.I2841, tree.caseDe.I5500, tree.caseDe.I2770
assert(bronze.qty == 30 and bronze.made == 30 and bronze.crafts == 15 and #bronze.parents == 2, "une case bronze pour les deux")
assert(copper.qty == 15 and copper.need == 15 and #copper.parents == 1 and pearl.qty == 3, "cuivre sous le bronze seulement")
-- « – » sur le bronze : acheté tout fait. « + » quand l'achat est moins cher : décomposé quand même.
local bought = both({ [2841] = "acheter" })
assert(bought.caseDe.I2841.need == 30 and bought.caseDe.I2841.made == 0 and not bought.caseDe.I2770, "bronze acheté")
assert(bought.caseDe.I2841.craftable and bought.caseDe.I2841.choix == "acheter", "le « + » reste proposé, le choix se voit")
mk[2841].tiers[1].price = 1
blocsDonnees()
assert(both().caseDe.I2841.made == 0, "bronze à 1 pc : acheté d'office")
assert(both({ [2841] = "fabriquer" }).caseDe.I2841.made == 30, "décomposé à la main")
-- Blocs : marteau et cuirasse = Forge (Bel en connaît 1 sur 2), bronze = Minage (Alt, 0 sur 1).
local res = both({ [2841] = "fabriquer" })
local hammer, plate = res.caseDe.T1, res.caseDe.T2
bronze = res.caseDe.I2841
-- Les artisans par leur nom complet « Prénom Nom » : c'est lui qui devient le joueur d'une commande, et chuchoter au
-- prénom seul échoue sur le serveur (LibCommune#35).
assert(hammer.who == "Bel Dupont" and hammer.whoKnows and plate.who == "Bel Dupont" and not plate.whoKnows, "forge : Bel (marteau connu, cuirasse à apprendre)")
assert(bronze.who == "Alt Dupont" and not bronze.whoKnows, "bronze : Alt a le minage")
local forge, mine = res.blocDe.Forge, res.blocDe.Minage
assert(#res.blocs == 2 and res.blocs[1] == forge and #forge.cases == 2 and #forge.recipes == 2 and forge.level == 100, "un bloc par métier")
assert(forge.best == "Bel Dupont" and mine.best == "Alt Dupont", "qui peut faire chaque bloc, par son nom complet")
-- Un bloc = une commande, par étapes : le minage (étape 1) livre 30 bronzes ; la forge (étape 2) livre le marteau et la
-- cuirasse, et reçoit le bronze en apport.
assert(mine.step == 1 and #mine.deliver == 1 and mine.qty[2841] == 30 and not next(mine.inputs), "étape 1 : le minage")
assert(forge.step == 2 and forge.qty[5541] == 1 and forge.qty[2870] == 1 and forge.inputs[2841], "étape 2 : la forge, bronze fourni")
-- Le bronze du minage pour le marteau et la cuirasse = UNE livraison Minage -> Forge, par Alt.
local o = res.livraisons[1]
assert(#res.livraisons == 1 and o.maker == "Minage" and o.client == "Forge" and o.player == "Alt Dupont", "une livraison Minage -> Forge")
assert(#o.lines == 1 and o.lines[1] == 2841 and o.qty[2841] == 30 and #o.edges == 2, "30 barres de bronze, deux liens regroupés")
bronzeR.profession = "Couture"
blocsDonnees()
res = both({ [2841] = "fabriquer" })
assert(res.caseDe.I2841.who == false and res.blocs[2].key == "Couture", "personne ne fait la couture : son bloc vient après")
bronzeR.profession = "Minage"
blocsDonnees()
print("Composants : blocs d'un projet OK")

-- Identité stable (Handshake#37, parti avec les projets) : un projet garde la sienne quand on supprime ou réordonne les autres ; son rang, lui,
-- ne dit que sa place dans la liste.
do
  local pa, pb, pc = ns.nouveauProjet(), ns.nouveauProjet(), ns.nouveauProjet()
  local idB = pb.id
  assert(pa.id and idB and pc.id and pa.id ~= idB and idB ~= pc.id and pa.id ~= pc.id, "une identité par projet")
  assert(ns.ouvrirProjet(pa.id) == pa and ns.projetCourant() == pa, "un projet s'ouvre par son identité")
  ns.supprimerProjet()
  assert(pb.id == idB and ns.ouvrirProjet(idB) == pb and not ns.ouvrirProjet(pa.id), "un autre supprimé : la même identité")
  assert(ns.nouveauProjet().id ~= pa.id, "une identité n'est jamais redonnée")
end
print("Composants : identité stable d'un projet OK")

-- Projet tenu (CONTEXT.md de Composants) : un autre module prend les lignes d'un projet en donnant une raison ; ajouter,
-- retirer une ligne, changer une quantité sont refusés avec cette raison telle quelle ; les choix de case restent libres.
do
  local RAISON = "tenu par le test"
  local p = ns.nouveauProjet({ lines = { { id = 5541, qty = 1 } } })
  ns.projetTenir(p, RAISON, { { id = 2870, qty = 2 } })
  assert(#p.lines == 1 and p.lines[1].id == 2870 and p.lines[1].qty == 2, "celui qui le tient en donne les lignes")
  local function refuse(quoi, ok, raison) assert(ok == false and raison == RAISON, quoi .. " : refusé avec sa raison, " .. tostring(raison)) end
  refuse("lignes", ns.projetPeut(p, "lignes"))
  refuse("ajouter une ligne", ns.projetAjouter(p, 5541, 1))
  refuse("changer une quantité", ns.projetQuantite(p, 1, 5))
  refuse("retirer une ligne", ns.projetRetirer(p, 1))
  assert(#p.lines == 1 and p.lines[1].qty == 2, "ses lignes n'ont pas bougé")
  assert(ns.projetPeut(p, "choix") and ns.projetChoix(p, 2841, "acheter") and p.choix[2841] == "acheter", "choix de case : libres")
end
print("Composants : projet tenu OK")

-- Dessin (Fenetre.lua) : étages, relais, bandes, titres des blocs.
mk[2841].tiers[1].price = 100
blocsDonnees()
local g = ns.dessinArbre(both())
bronze, pearl, copper = g.byKey.I2841, g.byKey.I5500, g.byKey.I2770
assert(g.cols == 3 and bronze.col == 1 and pearl.col == 1 and copper.col == 2, "étages : bronze et perle en 1, minerai en 2")
for _, n in ipairs(g.nodes) do -- pas de chevauchement dans un étage
  for _, m in ipairs(g.nodes) do
    assert(n == m or n.col ~= m.col or math.abs(n.y - m.y) >= 50, "cases superposées")
  end
end
assert(ns.dessinArbre(both({ [2841] = "acheter" })).cols == 2, "bronze acheté : plus d'étage 2")
-- Lien qui saute un étage (ta capture : barre de fer commandée + haubert qui en consomme) : il passe par un relais à
-- l'étage 1, et aucune case de cet étage ne lui marche dessus.
do
  local p = ns.nouveauProjet({ lines = { { id = 2841, qty = 2 }, { id = 5541, qty = 1 } } }) -- bronze commandé + marteau
  ns.projetChoix(p, 2841, "fabriquer")
  local gr = ns.dessinArbre(ns.projetArbre(p, TOUT))
  local e
  for _, x in ipairs(gr.edges) do if x.from.key == "T1" and x.to.key == "I2770" then e = x end end
  assert(e and #e.path == 3 and e.path[2].kind == "relay" and e.path[2].col == 1, "relais à l'étage 1")
  local r = e.path[2]
  for _, n in ipairs(gr.nodes) do
    assert(n.col ~= 1 or r.y + 10 <= n.y or n.y + 42 <= r.y, "une case de l'étage 1 recouvre le lien")
  end
end
do
  local gr = ns.dessinArbre(both({ [2841] = "fabriquer" }))
  local forge = gr.groupOf.Forge
  assert(forge.label == "Étape 2 · Forge · niv. 100 requis · Bel Dupont 164 (1/2) · temps inconnu", forge.label)
  -- Rectangles : chaque métier dans sa bande, aucune case d'un autre dans son rectangle.
  for _, grp in ipairs(gr.groups) do
    local top, bottom, left, right = math.huge, -math.huge, math.huge, -math.huge
    for _, n in ipairs(grp.cards) do
      top, bottom = math.min(top, n.y), math.max(bottom, n.y + 42)
      left, right = math.min(left, n.col), math.max(right, n.col)
    end
    for _, n in ipairs(gr.nodes) do
      local inside = n.col >= left and n.col <= right and n.y + 42 > top and n.y < bottom
      assert(not inside or n.band == grp.key, "une case d'un autre dans le rectangle de " .. grp.key)
    end
  end
  assert(gr.byKey.I2770.band == "Minage", "minerai sous le bronze : dans la bande du minage")
  bronzeR.profession = "Couture"
  blocsDonnees()
  gr = ns.dessinArbre(both({ [2841] = "fabriquer" }))
  assert(gr.groupOf.Couture.label == "Étape 1 · Couture · personne de ta liste · temps inconnu", gr.groupOf.Couture.label)
  for _, n in ipairs(gr.nodes) do -- rien ne se chevauche, bande sans artisan comprise
    for _, m in ipairs(gr.nodes) do
      assert(n == m or n.col ~= m.col or n.y + 42 <= m.y or m.y + 42 <= n.y, "cases superposées")
    end
  end
  bronzeR.profession = "Minage"
  blocsDonnees()
  -- L'emplacement du bloc (API.lua) : un bloc confié se réduit à une seule case. La forge (marteau, cuirasse) : la case du
  -- marteau la représente, la cuirasse s'y fond ; le bronze qui y entre (un autre bloc) et la perle (achetée, de sa part)
  -- restent liés à elle, un lien par paire, sans quantité quand deux liens s'y fondent.
  local res = both({ [2841] = "fabriquer" })
  local cases, liens = ns.reduire(res, nil)
  assert(cases == res.cases and liens == res.liens, "rien de confié : l'arbre tel quel")
  gr = ns.dessinArbre(res, { Forge = true })
  local forge = gr.groupOf.Forge
  local garde = {}
  for _, n in ipairs(gr.nodes) do garde[n.key] = n end
  assert(forge.case == res.caseDe.T1 and garde.T1 and not garde.T2, "la forge : une seule case, celle du marteau")
  assert(garde.I2841 and garde.I2770 and garde.I2771, "le minage reste entier")
  assert(#forge.cards == 1 or (#forge.cards == 2 and garde.I5500), "dans sa bande : sa case (et la perle, prise aussi ailleurs)")
  local vers = {}
  for _, e in ipairs(gr.edges) do vers[e.from.key .. ">" .. e.to.key] = (vers[e.from.key .. ">" .. e.to.key] or 0) + 1 end
  assert(vers["T1>I2841"] == 1 and not vers["T2>I2841"], "un seul lien de la forge au bronze")
  -- Le minage confié : le bronze le représente, le minerai (sa part, pris par personne d'autre) sort du dessin.
  gr = ns.dessinArbre(both({ [2841] = "fabriquer" }), { Minage = true })
  garde = {}
  for _, n in ipairs(gr.nodes) do garde[n.key] = n end
  assert(garde.I2841 and not garde.I2770 and not garde.I2771 and garde.T1 and garde.T2, "le minage : le bronze seul, la forge entière")
  assert(gr.cols == 2, "plus d'étage pour le minerai")
end
print("Composants : dessin de l'arbre (étages, relais, bandes) OK")

-- L'emplacement des Besoins (Composants#27) : un bloc confié sort des Besoins (ses cases et ce qui n'est fabriqué que pour
-- lui), et du coût à acheter ; ce que le joueur lui donne (aDonner) y reste, une ligne comme les autres. Réunir →
-- Fabriquer et Fabriquer → Fini attendent clos. Marteau + cuirasse : forge (perle, bronze du minage), minage (cuivre, étain).
do
  local p = ns.nouveauProjet({ name = "Confié", lines = { { id = 5541, qty = 1 }, { id = 2870, qty = 1 } } })
  ns.projetChoix(p, 2841, "fabriquer")
  local function lignes()
    local t, cout = {}, 0
    for _, r in ipairs((ns.orderNeeds(ns.besoinsArbre(p, TOUT)))) do t[r.id], cout = r, cout + r.cost end
    return t, cout
  end
  local l, cout = lignes()
  assert(l[2770] and l[2771] and l[5500] and not l[2841], "sans fournisseur : cuivre, étain, perle")
  local confier, donne, clos = {}, nil, false
  local avant = Composants.Emplacements({ confie = function(_, b) return confier[b and b.key or true] end,
    aDonner = function() return donne end, clos = function() return clos end })
  confier.Minage = true
  local l2, cout2 = lignes()
  assert(not l2[2770] and not l2[2771] and l2[5500], "le minage confié : cuivre et étain sortent, la perle reste")
  assert(cout2 < cout, "ni dans le coût à acheter")
  confier = { Forge = true }
  l = lignes()
  assert(l[2770] and l[2771] and not l[5500], "la forge confiée : sa perle sort ; le bronze, du minage, se fait toujours")
  donne = { [5500] = true }
  l = lignes()
  assert(l[5500] and l[5500].required == 3, "la perle donnée à la forge : une ligne des Besoins (il faut l'avoir sur soi)")
  confier, donne = { [true] = true }, { [2841] = true }
  l = lignes()
  assert(l[2770] and l[2771], "le bronze donné, que je fais : son cuivre et son étain restent des Besoins")
  confier, donne = { [true] = true }, nil
  assert(next((lignes())) == nil, "le projet entier confié : rien à réunir")
  -- Tout réuni (rien à réunir) mais pas clos : on reste en Réunir ; clos : Fabriquer. Fini attend clos aussi.
  assert(ns.lancer(p) == p and ns.phase(p) == "reunir", "Lancer, même si ce qui est confié n'est pas arrivé")
  assert(not ns.avancerPhase(p) and ns.phase(p) == "reunir", "pas clos : Réunir")
  clos = true
  assert(ns.avancerPhase(p) and ns.phase(p) == "fabriquer", "clos : Fabriquer")
  local projetFini = ns.projetFini
  ns.projetFini = function() return true end
  clos = false
  assert(not ns.avancerPhase(p) and ns.phase(p) == "fabriquer", "plus rien à fabriquer, pas clos : pas Fini")
  clos = true
  assert(ns.avancerPhase(p) and ns.phase(p) == "fini", "clos : Fini")
  -- Les phases dites par le fournisseur : lancer refuse Lancer (le fil aussi), fini décide seul de Fini.
  local refus, fini = "à signer", nil
  Composants.Emplacements({ lancer = function() return refus end, fini = function() return fini end, clos = function() return true end })
  ns.projetPhase(p, "preparer")
  local q, raison = ns.lancer(p)
  assert(q == nil and raison == "à signer" and ns.phase(p) == "preparer", "lancer refusé : Préparer, avec sa raison")
  q, raison = ns.allerPhase(p, "fabriquer")
  assert(q == nil and raison == "à signer" and ns.phase(p) == "preparer", "le fil ne contourne pas le refus")
  assert(ns.allerPhase(p, "preparer") == p, "rester en Préparer : permis")
  assert(ns.refusLancer(ns.brouillon()) == nil, "jamais demandé pour le Brouillon")
  refus = nil
  assert(ns.lancer(p) == p and ns.phase(p) == "reunir", "permis : Réunir")
  ns.allerPhase(p, "fabriquer")
  fini = false
  assert(not ns.avancerPhase(p) and ns.phase(p) == "fabriquer", "fini faux : pas Fini, même plus rien à fabriquer et clos")
  fini = nil
  assert(ns.avancerPhase(p) and ns.phase(p) == "fini", "fini nil : la règle de Composants")
  ns.projetPhase(p, "reunir")
  ns.projetFini = function() return false end
  fini = true
  assert(ns.avancerPhase(p) and ns.phase(p) == "fini", "fini vrai : Fini depuis Réunir, sans l'arbre")
  ns.projetFini = projetFini
  -- Une erreur chez le fournisseur : signalée, pas clos.
  local erreurs, handler = {}, geterrorhandler
  geterrorhandler = function() return function(e) erreurs[#erreurs + 1] = e end end
  Composants.Emplacements({ clos = function() error("boum") end })
  assert(not ns.closEmplacement(p) and #erreurs == 1, "erreur : pas clos, signalée")
  geterrorhandler = handler
  -- La Phase et la part confiée vivent dans le Projet (Composants#55) : une avance interroge fini et clos une fois chacun,
  -- et la part confiée se calcule sans fenêtre.
  local appels = {}
  local function compte(champ, r) return function() appels[champ] = (appels[champ] or 0) + 1 return r end end
  Composants.Emplacements({ fini = compte("fini", nil), clos = compte("clos", true), confie = function(_, b) return b and b.key == "Forge" end,
    aDonner = function() return { [5500] = true } end })
  ns.projetPhase(p, "reunir")
  ns.avancerPhase(p)
  assert(appels.fini == 1 and appels.clos == 1, ("une avance : fini %s, clos %s"):format(tostring(appels.fini), tostring(appels.clos)))
  local res = ns.projetArbre(p, TOUT)
  local part, entier, confies = ns.partConfiee(p, res)
  assert(not entier and confies.Forge and not confies.Minage, "la forge confiée, pas le minage")
  assert(part[res.caseDe.T1] and part[res.caseDe.T2] and not part[res.caseDe.I2841] and not part[res.caseDe.I5500],
    "la part confiée : marteau et cuirasse ; ni le bronze (du minage) ni la perle (donnée)")
  assert(ns.partDesBlocs(res, confies)[res.caseDe.I5500], "la part des blocs, elle, garde la perle")
  local fen = io.open("Composants/Fenetre.lua"):read("*a")
  for _, mot in ipairs({ "aDonner", "function ns.partConfiee", "\"clos\"", "f.clos", "\"apports\"", "pcall(fn" }) do
    assert(not fen:find(mot, 1, true), "plus dans la fenêtre : " .. mot)
  end
  local bes = io.open("Composants/Besoins.lua"):read("*a")
  assert(not bes:find("projetPhase", 1, true) and not bes:find("finiEmplacement", 1, true), "les Besoins ne recopient plus la règle des phases")
  Composants.Emplacements(avant)
  assert(ns.closEmplacement(p), "sans fournisseur : clos")
  Composants.Supprimer(p.id)
end
print("Composants : l'emplacement des Besoins (part confiée, aDonner, clos ; lancer, fini) OK")

-- Une matière partagée avec un bloc commandé (Composants#56, CONTEXT.md, Besoins) : seule ma part dans mes Besoins. Le
-- marteau (Forge, confiée) prend 10 bronzes, le tube (Ingénierie, à moi) 4 ; le bronze est acheté.
do
  local function poser(sacs)
    donnees({ hv = mk, sacs = sacs, recettes = {
      [1] = { name = "Marteau", output = 5541, profession = "Forge", reagents = { { id = 2841, qty = 10 }, { id = 5500, qty = 1 } } },
      [4] = { name = "Tube en bronze", output = 4371, profession = "Ingénierie", reagents = { { id = 2841, qty = 4 } } } },
      metiers = { [MOI] = { Forge = { rang = 100, connues = ens({ 1 }) }, ["Ingénierie"] = { rang = 100, connues = ens({ 4 }) } } } })
  end
  mk[4371] = { tiers = { { price = 99999, qty = 9 } } }
  poser({ [2841] = 1 })
  local p = ns.nouveauProjet({ name = "Partagé", lines = { { id = 5541, qty = 1 }, { id = 4371, qty = 1 } } })
  ns.projetChoix(p, 2841, "acheter")
  local donne
  local avant = Composants.Emplacements({ confie = function(_, b) return b and b.key == "Forge" end, aDonner = function() return donne end })
  local function ligne(id)
    for _, r in ipairs((ns.orderNeeds(ns.besoinsArbre(p, TOUT)))) do if r.id == id then return r end end
  end
  local r = ligne(2841)
  assert(r and r.required == 4 and r.need == 3, ("ma part : 4 bronzes, 3 à acheter (%s, %s)"):format(r and r.required, r and r.need))
  assert(r.cost == commune.PrixAchat(2841, 3), "le coût : 3 bronzes")
  assert(not ligne(5500), "la perle, au marteau seul, sort entière")
  local achat
  for _, a in ipairs(Composants.AAcheter()) do if a.projet == "Partagé" and a.id == 2841 then achat = a.qte end end
  assert(achat == 3, "AAcheter : la même quantité, " .. tostring(achat))
  -- Le dessin : la case du bronze dit ma part, et le contrat de la forge n'y est plus relié.
  local res = ns.besoinsArbre(p, TOUT)
  local g = ns.dessinArbre(res, { Forge = true }, res.horsBesoins)
  local bronze, relie
  for _, n in ipairs(g.nodes) do if n.key == "I2841" then bronze = n end end
  for _, e in ipairs(g.edges) do if e.to.key == "I2841" and e.from.key == "T1" then relie = true end end
  assert(bronze and bronze.qty == r.required and not relie, "la case dessinée : 4, sans lien au contrat")
  -- La Lettre : ma part seulement (6 en sac, 4 partent).
  poser({ [2841] = 6 })
  res = ns.besoinsArbre(p, TOUT)
  local l = ns.contenuLettre(res, { { sac = 0, emplacement = 1, id = 2841, count = 6 } })
  assert(#l == 1 and #l[1] == 1 and l[1][1].n == 4, "la Lettre emporte ma part : " .. tostring(l[1] and l[1][1] and l[1][1].n))
  -- Les bronzes donnés à l'artisan : entiers, et reliés au contrat.
  donne = { [2841] = true }
  r = ligne(2841)
  assert(r.required == 14 and r.need == 8, "donnés : 14, 8 à acheter")
  res = ns.besoinsArbre(p, TOUT)
  g = ns.dessinArbre(res, { Forge = true }, res.horsBesoins)
  relie = false
  for _, n in ipairs(g.nodes) do if n.key == "I2841" then bronze = n end end
  for _, e in ipairs(g.edges) do if e.to.key == "I2841" and e.from.key == "T1" then relie = true end end
  assert(bronze.qty == 14 and relie, "donnés : la case dit 14, reliée au contrat")
  Composants.Emplacements(avant)
  Composants.Supprimer(p.id)
  mk[4371] = nil
  blocsDonnees()
end
print("Composants : matière partagée avec un bloc commandé, ma part seulement OK")

-- Suggestions : la barre de recherche du socle (AzerothCommune#60), plus de copie ni d'index d'objets à Composants.
local fen = io.open("Composants/Fenetre.lua"):read("*a")
assert(fen:find("AzerothCommune.RechercheObjets(", 1, true) and not io.open("Composants/Recherche.lua"), "la barre du socle")
assert(not fen:find("itemIndex", 1, true) and not fen:find("low:find", 1, true) and ns.rechercheObjets == nil, "plus de recherche à soi")
print("Composants : suggestions OK")



local function link(id, name) return ("|cff1eff00|Hitem:%d::::::::31:::::::::|h[%s]|h|r"):format(id, name) end
donnees({ objets = { [7963] = { nom = "Claymore en mithril", lien = link(7963, "Claymore en mithril") },
  [3858] = { nom = "Minerai de mithril" }, [7989] = { nom = "Plans : Claymore en mithril" } } })
-- Besoins : composants pas fabriqués avec ce qu'on a ; recette pas apprise -> l'objet « Plans : … ».
local res = { cases = {
  { id = 7963, kind = "target", qty = 1, made = 1, need = 0, have = { 0, 0, 0, 0 }, unknown = true, recipe = { name = "Claymore en mithril" } },
  { id = 3858, kind = "item", qty = 36, made = 0, need = 30, cost = 3000, have = { 6, 0, 0, 0 }, how = "HV" },
  { id = 7920, kind = "item", qty = 1, made = 0, need = 0, cost = 0, have = { 1, 0, 0, 0 } },
}, total = 3000 }
local rows, recipes = ns.orderNeeds(res)
assert(#rows == 2 and rows[1].id == 3858 and rows[1].required == 36 and rows[2].need == 0, "manquants d'abord, le complet ensuite")
assert(#recipes == 1 and recipes[1].item == 7989, "recette trouvée par son nom")
-- Une recette de maître (aucun objet ne l'apprend) : pas d'objet, son métier ; un patron connu de la base : cet objet.
res.cases[1] = { id = 7964, kind = "target", qty = 1, made = 1, need = 0, have = { 0, 0, 0, 0 }, unknown = true,
  recipe = { name = "Pierre à aiguiser solide", profession = "Forge" } }
rows, recipes = ns.orderNeeds(res)
assert(#recipes == 1 and recipes[1].item == nil and recipes[1].metier == "Forge", "recette de maître : pas d'objet")
res.cases[1].recipe.patron = 7990
assert(ns.orderNeeds(res) and select(2, ns.orderNeeds(res))[1].item == 7990, "le patron de la base")
print("Composants : besoins OK")

aucunReleve("après les calculs")

-- Les recettes connues de tous mes persos, par le socle (Personnages, Metiers) : les artisans.
local ALT, SANS = "Player-6942-00000A17", "Player-6942-00005A25"
donnees({ recettes = { [1] = { name = "Fonte du bronze", output = 2841, reagents = { { id = 2840, qty = 1 } } } },
  hv = { [2840] = { tiers = { { price = 50, qty = 99 } } } }, scan = "hier",
  personnages = { [ALT] = { nom = "Alt Dupont" }, [SANS] = { nom = "Sans Dupont" } },
  metiers = { [ALT] = { Forge = { rang = 50, max = 75, connues = ens({ 9 }) }, Couture = { rang = 120 } } },
  inventaires = { [ALT] = { [2840] = { sacs = 4 } } } })
local alt, sans
for _, e in ipairs(ns.crafters()) do if e.key == ALT then alt = e elseif e.key == SANS then sans = e end end
assert(alt and alt.name == "Alt Dupont" and alt.ranks.Forge == 50 and alt.known[9], "artisan lu par le socle, son nom de sa fiche")
assert(alt.ranks.Couture == 120 and not sans, "métiers des persos par le socle ; sans métier relevé, pas d'artisan")
-- Mes autres persos (option « mes autres persos ») : leurs sacs, par le socle.
local bronze = ns.nouveauProjet({ lines = { { id = 2841, qty = 6 } } })
local arbreAlts = ns.projetArbre(bronze, { alts = true, unlearned = true })
assert(arbreAlts.caseDe.I2840.have[4] == 4 and arbreAlts.caseDe.I2840.need == 2, "sacs d'un autre perso déduits")
assert(ns.texteHV() == "HV du hier", "la date du scan du socle")
aucunReleve("recettes connues")
print("Composants : recettes connues des persos de la base OK")

-- Les données relevées, toutes par le socle : noms d'objets (TrouverObjet), sacs et banque du perso connecté, l'HV d'un
-- fournisseur ; jamais rien de relevé dans ComposantsDB. Les noms qui lui manquent, le socle les demande au serveur.
AC.remplir({})
assert(not ns.recipes()[5] and not next(ns.crafters()), "rien de relevé")
-- Minage relevé par le socle (fenêtre de métier).
local CUIVRE = {
  [5] = { name = "Fonte du cuivre", profession = "Minage", output = 2840, reagents = { { id = 2770, qty = 1 } } },
  [6] = { name = "Fonte du bronze", profession = "Minage", output = 2841, reagents = { { id = 2840, qty = 1 } } } }
local MINAGE = { [MOI] = { Minage = { rang = 75, max = 150, connues = ens({ 5 }) } } }
donnees({ recettes = CUIVRE, metiers = MINAGE, objets = { [2840] = { nom = "Barre de cuivre" } } })
assert(ns.recipes()[5] and ns.findItem("barre de cuivre") == 2840 and ns.findItem("Fonte du cuivre") == 2840, "un objet par son nom, ou celui de sa recette")
local moi = ns.crafters()[1]
assert(moi.key == MOI and moi.ranks.Minage == 75 and moi.known[5] and not moi.known[6], "artisan : mon perso et ses recettes connues")
-- Sacs (lus à l'instant, par le socle) et banque (dernier passage) du perso connecté, déduits du calcul.
donnees({ recettes = CUIVRE, metiers = MINAGE, sacs = { [2770] = 2 }, banque = { [2770] = 3 } })
local cuivre = ns.nouveauProjet({ lines = { { id = 2840, qty = 10 } } })
local arbreSeul = ns.projetArbre(cuivre, { bags = true, bank = true, alts = true })
local minerai = arbreSeul.caseDe.I2770
assert(minerai.have[1] == 2 and minerai.have[3] == 3 and minerai.have[4] == 0 and minerai.need == 5, "sacs et banque du perso, pas d'autres persos")
-- HV : ni scan du socle ni fournisseur, rien à acheter ; la fenêtre dit comment l'avoir.
assert(minerai.unpriced and commune.Cours(2770) == nil, "pas de prix de l'HV")
assert(ns.texteHV() == "HV jamais scanné : ouvre l'hôtel des ventes", "HV : " .. ns.texteHV())
-- Avec Auctionator (fournisseur) : ses prix du jour, sans paliers.
Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return id == 2770 and 30 or nil end,
  GetAuctionAgeByItemID = function() return 0 end } } }
donnees({ recettes = CUIVRE, metiers = MINAGE, sacs = { [2770] = 2 }, banque = { [2770] = 3 } })
arbreSeul = ns.projetArbre(cuivre, { bags = true, bank = true })
assert(arbreSeul.caseDe.I2770.cost == 5 * 30 and ns.texteHV() == "prix de l'HV : Auctionator", "prix d'Auctionator")
Auctionator = nil
aucunReleve("catalogue pas encore relevé, fournisseur")
-- Compétence requise affichée dans les blocs : le level de la base des recettes (de sa réserve), aussi pour une recette vue
-- pas apprise (5).
CUIVRE[5].level = 25
CUIVRE[9002] = { name = "Armure verte en cuir", profession = "Travail du cuir", output = 4255, level = 175, reagents = { { id = 4234, qty = 9 } } }
donnees({ recettes = CUIVRE, metiers = MINAGE })
local verte = ns.projetArbre(ns.nouveauProjet({ lines = { { id = 4255, qty = 1 }, { id = 2840, qty = 1 } } }),
  { unlearned = true, force = { [4255] = "fabriquer", [2840] = "fabriquer" } })
local niveaux = {}
for _, g in ipairs(verte.blocs) do for _, r in ipairs(g.recipes) do niveaux[r.key] = r.level end end
assert(niveaux[9002] == 175 and niveaux[5] == 25, "compétence requise de la réserve : " .. tostring(niveaux[9002]) .. ", " .. tostring(niveaux[5]))
local demo = ns.demoProjet("hasard")
assert(demo.name == "Essai : au hasard" and #demo.lines == 1 and demo.lines[1].id == 2841, "essai : le bronze (son cuivre se fabrique)")
assert(#ns.demoProjet().lines == 3 and ns.demoProjet("ceinture").lines[1].id == 10721, "essais choisis : le set, les ceintures")
aucunReleve("relevés par le socle")
print("Composants : noms par le socle, sacs et banque, fournisseur de l'HV, compétence requise OK")

-- Choix de case par projet (CONTEXT.md) : deux projets aux mêmes lignes ; le choix de l'un ne change ni l'arbre ni les
-- blocs de l'autre.
donnees({ scan = "hier", hv = { [2770] = { tiers = { { price = 10, qty = 999 } } }, [2771] = { tiers = { { price = 10, qty = 999 } } },
  [2841] = { tiers = { { price = 100, qty = 999 } } }, [5541] = { tiers = { { price = 99999, qty = 9 } } } },
  recettes = {
    [1] = { name = "Marteau", output = 5541, profession = "Forge", reagents = { { id = 2841, qty = 10 } } },
    [3] = { name = "Fonte du bronze", output = 2841, made_min = 2, profession = "Minage", reagents = { { id = 2770, qty = 1 }, { id = 2771, qty = 1 } } },
    [4] = { name = "Tube en bronze", output = 4371, profession = "Ingénierie", reagents = { { id = 2841, qty = 4 } } } } })
-- Les entrées d'un bloc (#57) : la quantité lien par lien, et ce qu'un autre bloc livre. Le marteau (Forge, 10 barres) et
-- le tube (Ingénierie, 4 barres) se partagent la case du bronze (14) : 10 entrent dans la Forge, 4 dans l'Ingénierie.
do
  local p = Composants.NouveauProjet({ lines = { { id = 5541, qty = 1 }, { id = 4371, qty = 1 } } })
  Composants.Choix(p, 2841, "fabriquer")
  local a = Composants.Arbre(p, true)
  local function entree(b, id) for _, e in ipairs(b.entre) do if e.id == id then return e end end end
  local forge, inge, mine = a.blocDe.Forge, a.blocDe["Ingénierie"], a.blocDe.Minage
  assert(entree(forge, 2841).qty == 10 and entree(forge, 2841).autreBloc == true, "la Forge reçoit 10 barres du minage, pas 14")
  assert(entree(inge, 2841).qty == 4 and entree(inge, 2841).autreBloc == true, "l'Ingénierie en reçoit 4")
  assert(entree(mine, 2770).qty == 7 and entree(mine, 2770).autreBloc == false, "le minerai acheté : pas d'un autre bloc")
  assert(mine.livre[1].id == 2841 and mine.livre[1].qty == 14, "le minage livre les 14 barres")
  Composants.Supprimer(p.id)
end
do
  local pa = Composants.NouveauProjet({ lines = { { id = 5541, qty = 1 } } })
  local pb = Composants.NouveauProjet({ lines = { { id = 5541, qty = 1 } } })
  local function bronze(q) local m = Composants.Arbre(q, true).blocDe.Minage return m and m.livre[1].id == 2841 and m.livre[1].qty or 0 end
  assert(bronze(pb) == 10, "témoin : le bronze se fond")
  assert(Composants.Choix(pa, 2841, "acheter") and pa.choix[2841] == "acheter" and not pb.choix, "le choix va au projet A")
  assert(bronze(pa) == 0 and not Composants.Arbre(pa, true).blocDe.Minage, "projet A : bronze acheté, plus de bloc du minage")
  assert(bronze(pb) == 10, "projet B : inchangé")
  assert(Composants.Choix(pa, 2841, nil) and pa.choix == nil, "sans choix : le calcul des prix décide")
end
print("Composants : choix de case propres à chaque projet OK")

-- Projet tenu, suite : appelé de nouveau, il remet les lignes à jour en gardant les choix de case ; lâché, tout se change.
do
  local p = Composants.NouveauProjet({ lines = { { id = 5541, qty = 1 } } })
  Composants.Choix(p, 2841, "acheter")
  Composants.Tenir(p, "tenu par le test", { { id = 5541, qty = 2 } })
  Composants.Tenir(p, "tenu par le test", { { id = 5541, qty = 3 } })
  assert(p.lines[1].qty == 3 and p.choix[2841] == "acheter" and not Composants.Ajouter(p, 2841, 1), "lignes remises à jour, choix gardés")
  Composants.Tenir(p, nil)
  assert(Composants.Peut(p, "lignes") and Composants.Ajouter(p, 2841, 1) and #p.lines == 2, "lâché : ses lignes se changent")
end
print("Composants : projet tenu remis à jour, lâché OK")

-- « Ce projet a changé » (API) : chaque modification le signale, avec ce qui a changé ; la suppression rend le projet parti.
do
  local vu = {}
  Composants.QuandChange(function(p, quoi) vu[#vu + 1] = quoi .. ":" .. tostring(p.id) end)
  local p = Composants.NouveauProjet()
  local id = tostring(p.id)
  Composants.Ajouter(p, 5541, 1); Composants.Quantite(p, 1, 2); Composants.Choix(p, 2841, "acheter"); Composants.Renommer(p, "x")
  Composants.Tenir(p, "r"); Composants.Retirer(p, 1); Composants.Tenir(p, nil); Composants.Retirer(p, 1)
  assert(Composants.Supprimer(p.id) == p and not Composants.Projet(p.id), "supprimé par son identité")
  local attendu = table.concat({ "nouveau", "lignes", "lignes", "choix", "nom", "tenu", "tenu", "lignes", "supprime" }, ":" .. id .. ",") .. ":" .. id
  assert(table.concat(vu, ",") == attendu, table.concat(vu, ","))
  assert(Composants.Supprimer(p.id) == nil, "déjà parti : rien")
  -- Un rappel qui plante ne prive pas les autres (erreur au jeu).
  local erreurs, apres = {}, false
  geterrorhandler = function() return function(e) erreurs[#erreurs + 1] = e end end
  Composants.QuandChange(function() error("boum") end)
  Composants.QuandChange(function() apres = true end)
  Composants.NouveauProjet()
  assert(#erreurs == 1 and apres, "un rappel qui plante ne prive pas les autres")
end
print("Composants : signal « ce projet a changé » OK")

-- L'API publique (README.md) : le global Composants, rien d'autre.
do
  local API = { "NouveauProjet", "Projet", "Projets", "Renommer", "Supprimer", "Ajouter", "Quantite", "Retirer", "Choix", "Peut",
    "Tenir", "Arbre", "AAcheter", "QuandChange", "Ouvrir", "Rafraichir", "Emplacements" }
  local n = 0
  for _ in pairs(Composants) do n = n + 1 end
  for _, f in ipairs(API) do assert(type(Composants[f]) == "function", "Composants." .. f) end
  assert(n == #API, "l'API publique, rien de plus")
  local readme = assert(io.open("Composants/README.md"), "README.md"):read("*a")
  for _, f in ipairs(API) do assert(readme:find("C." .. f .. "(", 1, true), "README : Composants." .. f) end
  local p = Composants.NouveauProjet({ name = "API", lines = { { id = 5541, qty = 1 } } })
  assert(Composants.Projet(p.id) == p and Composants.Projets()[#Composants.Projets()] == p, "lire par identité, lister")
  -- L'arbre d'une table { lines, choix } qui n'est pas un projet (la part d'une commande Handshake), sans stock déduit.
  local part = Composants.Arbre({ lines = { { id = 2841, qty = 4 } }, choix = { [2841] = "fabriquer" } }, true)
  local mine = part.blocDe.Minage
  local function entre(b, id) for _, e in ipairs(b.entre) do if e.id == id then return e end end end
  assert(mine and mine.livre[1].id == 2841 and mine.livre[1].qty == 4 and entre(mine, 2770).qty == 2
    and entre(mine, 2770).autreBloc == false, "l'arbre d'une part")
  -- Composants.Arbre ne rend que des faits nommés (#57) : une table neuve, aucun champ de l'intérieur (cases, plan…).
  local PROMIS = {
    arbre = { blocs = "blocs", blocDe = "blocDe", entrees = "paires", apports = "paires", lignes = "lignes", total = true, incomplete = true },
    bloc = { key = true, best = true, artisans = "artisans", livre = "paires", entre = "entrees" },
    artisan = { name = true, rank = true, known = true }, paire = { id = true, qty = true },
    entree = { id = true, qty = true, autreBloc = true }, ligne = { cout = true, apports = "qtes" },
  }
  local function liste(t, forme, quoi) for _, x in ipairs(t) do forme(x, quoi) end end
  local function champs(t, promis, quoi)
    for k, v in pairs(t) do
      local f = promis[k]
      assert(f, ("%s : champ non promis « %s »"):format(quoi, tostring(k)))
      if f == "blocs" then liste(v, function(b) champs(b, PROMIS.bloc, "bloc") end)
      elseif f == "blocDe" then
        for m, b in pairs(v) do
          local dans = false
          for _, x in ipairs(t.blocs or {}) do dans = dans or x == b end
          assert(dans and b.key == m, "blocDe[métier] : le bloc de blocs qui a cette clé")
          champs(b, PROMIS.bloc, "bloc")
        end
      elseif f == "paires" then liste(v, function(x) champs(x, PROMIS.paire, quoi .. "." .. k) end)
      elseif f == "entrees" then liste(v, function(x) champs(x, PROMIS.entree, "entrée") end)
      elseif f == "artisans" then liste(v, function(x) champs(x, PROMIS.artisan, "artisan") end)
      elseif f == "lignes" then liste(v, function(x) champs(x, PROMIS.ligne, "ligne") end)
      elseif f == "qtes" then for id, q in pairs(v) do assert(type(id) == "number" and type(q) == "number", "apports d'une ligne") end end
    end
  end
  local pa = Composants.NouveauProjet({ lines = { { id = 5541, qty = 1 }, { id = 2870, qty = 1 } } })
  Composants.Choix(pa, 2841, "fabriquer")
  local faits = Composants.Arbre(pa, true, { [2770] = true })
  assert(#faits.blocs > 1 and #faits.apports > 0 and #faits.lignes == 2, "un arbre à plusieurs blocs, avec un apport")
  champs(faits, PROMIS.arbre, "Composants.Arbre")
  champs(part, PROMIS.arbre, "Composants.Arbre")
  assert(Composants.Arbre(pa, true) ~= Composants.Arbre(pa, true), "une table neuve à chaque appel")
  Composants.Supprimer(pa.id)
end
print("Composants : API publique OK")

-- Le Brouillon (CONTEXT.md) : Ctrl+clic droit sur un objet (lien) l'y met, une fois, jamais dans le projet affiché ; il
-- n'est pas dans la liste des projets ; Lancer en fait un vrai projet (lignes et choix de case) et il se vide.
do
  C_Item.GetItemInfoInstant = function() return nil, nil, nil, nil, nil, 4 end -- une arme, pas une recette
  local ouvrir = ns.openCraftWindow
  ns.openCraftWindow = noop -- pas d'interface hors jeu
  local b = ns.brouillon()
  assert(ns.estBrouillon(b) and #b.lines == 0, "un Brouillon, vide au départ")
  local p = Composants.NouveauProjet()
  ns.ctrlClicDroit(link(5541, "Marteau"))
  assert(#p.lines == 0 and #b.lines == 1 and b.lines[1].id == 5541 and b.lines[1].qty == 1, "dans le Brouillon, pas le projet affiché")
  ns.projetQuantite(b, 1, 3)
  ns.ctrlClicDroit(link(5541, "Marteau"))
  assert(#b.lines == 1 and b.lines[1].qty == 3, "déjà dans le Brouillon : sa quantité ne bouge pas")
  ns.ctrlClicDroit("pas un lien")
  ns.ctrlClicDroit(link(2841, "Barre de bronze"))
  assert(#b.lines == 2 and #p.lines == 0, "deux objets au Brouillon")
  ns.openCraftWindow = ouvrir
  -- Hors de la liste des projets ; on l'affiche par la colonne des projets.
  for _, q in ipairs(Composants.Projets()) do assert(q ~= b, "le Brouillon dans la liste des projets") end
  assert(ns.ouvrirBrouillon() == b and ns.projetCourant() == b, "le Brouillon s'affiche")
  local n = #Composants.Projets()
  -- On y retire une ligne, on le vide.
  assert(ns.projetRetirer(b, 2) and #b.lines == 1, "une ligne retirée")
  ns.viderBrouillon()
  assert(#b.lines == 0, "vidé")
  -- Lancer : un vrai projet avec ses lignes et ses choix de case ; le Brouillon se vide.
  ns.projetAjouter(b, 5541, 2)
  ns.projetChoix(b, 2841, "acheter")
  ns.ouvrirBrouillon()
  local q = ns.lancer(b)
  assert(q and not ns.estBrouillon(q) and Composants.Projets()[#Composants.Projets()] == q, "un vrai projet, dans la liste")
  assert(#q.lines == 1 and q.lines[1].id == 5541 and q.lines[1].qty == 2 and q.choix[2841] == "acheter", "ses lignes, ses choix de case")
  assert(#b.lines == 0 and b.choix == nil and ns.projetCourant() == q, "le Brouillon vidé, le projet affiché")
  assert(ns.lancer(b) == nil and #Composants.Projets() == n + 1, "Brouillon vide : pas de projet vide")
  -- On n'y commande rien : Composants ne demande jamais au fournisseur des emplacements les apports du Brouillon.
  local demande
  local avant = Composants.Emplacements({ apports = function(x) demande = x return {} end })
  assert(ns.apportsEmplacement(b) == nil and not demande, "pas d'apports pour le Brouillon")
  assert(ns.apportsEmplacement(q) and demande == q, "un projet, si")
  Composants.Emplacements(avant)
end
print("Composants : Brouillon, Ctrl+clic droit OK")

-- Fabrication (CONTEXT.md) : une ligne « recette × nombre de fois » d'un projet tenu (une tranche de montée de Maîtrise).
-- Sa case racine est toujours fabriquée avec cette recette (ni stock pris, ni achat ; le choix de son objet ne vaut que
-- pour ses autres cases) ; une recette sans objet produit (un enchantement) n'a pour cases que ses composants ; dessous, les choix
-- de case restent libres, et ses Besoins comptent le stock de tous les persos comme pour les autres projets.
do
  local ALT = "Player-6942-00000A17"
  local function prix(pc) return { tiers = { { price = pc, qty = 999 } } } end
  donnees({ hv = { [2841] = prix(1), [2840] = prix(10), [3576] = prix(10), [2770] = prix(2), [10940] = prix(50) },
    recettes = {
      [2659] = { name = "Fonte du bronze", output = 2841, made_min = 2, profession = "Minage", reagents = { { id = 2840, qty = 1 }, { id = 3576, qty = 1 } } },
      [2657] = { name = "Fonte du cuivre", output = 2840, profession = "Minage", reagents = { { id = 2770, qty = 1 } } },
      [7420] = { name = "Enchanter le plastron - Vie mineure", profession = "Enchantement", reagents = { { id = 10940, qty = 1 } } } },
    sacs = { [2841] = 50, [10940] = 1 },
    personnages = { [ALT] = { nom = "Alt Dupont" } }, inventaires = { [ALT] = { [10940] = { sacs = 1 } } } })
  local p = Composants.NouveauProjet({ name = "Tranche" })
  Composants.Tenir(p, "tenu par Maîtrise", { { recette = 2659, fois = 5 }, { recette = 7420, fois = 3 } })
  -- La barre de bronze : 1 pc à l'HV, 50 en sac, fabriquée quand même, avec cette recette, 5 fois (2 barres par fonte).
  local res = ns.projetArbre(p, { unlearned = true })
  local barre = res.caseDe.T1
  assert(barre and barre.id == 2841 and barre.kind == "target" and barre.made == 10 and barre.crafts == 5 and barre.recipeKey == 2659
    and barre.need == 0, "fabrication : la case racine fabriquée avec sa recette")
  assert(res.caseDe.I2840.qty == 5 and res.caseDe.I3576.qty == 5 and #res.caseDe.I2840.parents == 1, "ses composants : 5 cuivres, 5 étains")
  assert(res.blocDe.Minage and res.blocDe.Minage.qty[2841] == 10, "son bloc : le minage livre les 10 barres")
  local avecStock = ns.projetArbre(p, { bags = true, alts = true, unlearned = true })
  assert(avecStock.caseDe.T1.made == 10 and avecStock.caseDe.T1.have[1] == 0, "les barres en sac ne sont pas prises")
  -- L'enchantement : aucune case pour lui, seulement sa poussière, en tête de l'arbre.
  assert(not res.caseDe.T2 and res.caseDe.I10940.qty == 3 and #res.caseDe.I10940.parents == 0, "enchantement : ses composants seulement")
  assert(res.total == 5 * 2 + 5 * 10 + 3 * 50, "le coût : les composants (cuivre fondu, étain, poussière), pas la barre")
  assert(ns.dessinArbre(res).byKey.I10940.col == 0, "la poussière de l'enchantement dessinée à l'étage des lignes")
  -- Choix de case : « acheter » l'objet d'une fabrication ne touche pas sa racine, toujours fabriquée (Composants#9) ; dessous, libres.
  assert(Composants.Choix(p, 2841, "acheter"), "acheter l'objet d'une fabrication : accepté (ses autres cases)")
  local achete = ns.projetArbre(p, { unlearned = true }).caseDe.T1
  assert(achete.made == 10 and achete.need == 0 and achete.choix == nil, "la racine reste fabriquée, sans choix affiché")
  Composants.Choix(p, 2841, nil)
  -- Tenir refuse des lignes invalides en entier, le projet reste tel quel (Composants#9).
  local lignesAvant = p.lines
  for _, bad in ipairs({ { { recette = 2659 } }, { { recette = 999999, fois = 1 } }, { { id = 2841 } } }) do
    local ok, raison = Composants.Tenir(p, "tenu par Maîtrise", bad)
    assert(ok == false and type(raison) == "string" and p.lines == lignesAvant, "Tenir : ligne invalide refusée")
  end
  assert(res.caseDe.I2840.made == 5, "témoin : le cuivre se fond (le minerai est moins cher)")
  assert(Composants.Choix(p, 2840, "acheter") and ns.projetArbre(p, { unlearned = true }).caseDe.I2840.made == 0, "dessous, libre : cuivre acheté")
  Composants.Choix(p, 2840, nil)
  -- Les Besoins : la barre fabriquée n'y est pas ; la poussière, avec le stock de mes sacs et d'un autre perso.
  local function besoin(r, id) for _, l in ipairs((ns.orderNeeds(r))) do if l.id == id then return l end end end
  local b = ns.besoinsArbre(p, { bags = true, alts = true, unlearned = true })
  local poussiere = besoin(b, 10940)
  assert(not besoin(b, 2841), "la barre fabriquée : rien à réunir")
  assert(poussiere and poussiere.required == 3 and poussiere.have[1] == 1 and poussiere.have[4] == 1 and poussiere.need == 1,
    "la poussière : 1 en sac, 1 chez un autre perso, 1 à acheter")
  assert(besoin(b, 2770).required == 5 and besoin(b, 3576).required == 5, "le minerai de cuivre et l'étain")
  -- Les fabrications faites (ns.compterFabrication, sur UNIT_SPELLCAST_SUCCEEDED) : seulement un projet lancé ; chacune pour
  -- un seul projet, l'affiché d'abord, sinon le premier de la liste à qui il en reste ; la ligne n'en demande plus que le reste.
  assert(ns.compterFabrication(2659) == nil and not p.faites, "en Préparer : rien de compté")
  local autre = Composants.NouveauProjet({ name = "Autre", lines = { { recette = 2659, fois = 1 } } }) -- l'affiché
  ns.projetPhase(p, "fabriquer"); ns.projetPhase(autre, "reunir")
  assert(ns.compterFabrication(2659) == autre and autre.faites[2659] == 1 and not p.faites, "l'affiché d'abord")
  assert(ns.projetFini(ns.projetArbre(autre)), "toutes faites : fini, ses composants ne sont plus demandés")
  assert(ns.projetArbre(autre).valeur == nil, "toutes faites : plus de valeur à l'HV")
  assert(ns.compterFabrication(2659) == p and p.faites[2659] == 1 and autre.faites[2659] == 1, "plus rien à l'affiché : le suivant")
  ns.compterFabrication(2659); ns.compterFabrication(2659)
  local reste = ns.projetArbre(p, { unlearned = true })
  assert(reste.caseDe.T1.made == 4 and reste.caseDe.T1.crafts == 2 and reste.caseDe.I2840.qty == 2, "3 faites sur 5 : 2 fontes, 4 barres")
  assert(reste.total == 2 * 2 + 2 * 10 + 3 * 50, "le coût du reste seulement")
  assert(besoin(ns.besoinsArbre(p, { bags = true, unlearned = true }), 2770).required == 2, "les Besoins du reste")
  assert(ns.allerPhase(p, "preparer") and p.faites[2659] == 3, "revenir à Préparer par le fil : rien d'oublié")
  assert(ns.compterFabrication(2659) == nil, "en Préparer : rien de compté")
  ns.projetPhase(p, "fabriquer")
  ns.compterFabrication(2659); ns.compterFabrication(2659)
  assert(ns.compterFabrication(2659) == nil and p.faites[2659] == 5, "les 5 faites : plus rien à compter")
  reste = ns.projetArbre(p, { unlearned = true })
  assert(reste.caseDe.T1.made == 0 and not reste.caseDe.I2840 and reste.caseDe.I10940.qty == 3, "la fonte finie ; l'enchantement reste")
  Composants.Tenir(p, "tenu par Maîtrise", { { recette = 2659, fois = 5 }, { recette = 7420, fois = 3 } })
  assert(not p.faites and p.phase == nil, "nouvelles lignes : les faites oubliées, Préparer")
  autre.phase = nil
  Composants.Supprimer(autre.id)
  -- Lâché, une ligne fabrication change de nombre de fois.
  Composants.Tenir(p, nil)
  assert(Composants.Quantite(p, 1, 7) and p.lines[1].fois == 7 and p.lines[1].qty == nil, "lâché : le nombre de fois se change")
  ns.projetPhase(p, "fabriquer"); ns.compterFabrication(2659); ns.compterFabrication(7420)
  assert(Composants.Quantite(p, 1, 6) and p.faites[2659] == nil and p.faites[7420] == 1, "Quantite : les faites de cette ligne oubliées")
  assert(Composants.Retirer(p, 2) and p.faites == nil, "Retirer : celles de la ligne retirée")
end
print("Composants : lignes fabrication d'un projet tenu OK")

-- Le temps de fabrication (AzerothCommune#70) : fabrications restantes × temps d'incantation (cast), par étape et en tout ;
-- une recette sans cast : « au moins » (ou « temps inconnu ») ; il suit le décompte des fabrications faites.
do
  local function prix(pc) return { tiers = { { price = pc, qty = 999 } } } end
  donnees({ hv = { [2840] = prix(10), [3576] = prix(10), [2770] = prix(2), [10940] = prix(50) },
    recettes = {
      [2659] = { name = "Fonte du bronze", output = 2841, made_min = 2, profession = "Minage", cast = 3, reagents = { { id = 2840, qty = 1 }, { id = 3576, qty = 1 } } },
      [2657] = { name = "Fonte du cuivre", output = 2840, profession = "Minage", reagents = { { id = 2770, qty = 1 } } }, -- sans cast
      [7420] = { name = "Enchanter le plastron - Vie mineure", profession = "Enchantement", cast = 5, reagents = { { id = 10940, qty = 1 } } } } })
  local p = Composants.NouveauProjet({ name = "Temps", lines = { { recette = 2659, fois = 5 }, { recette = 7420, fois = 3 } } })
  local res = ns.projetArbre(p, { unlearned = true }) -- 5 fontes de bronze × 3 s (des fabrications, pas les 10 barres), 3 enchantements × 5 s
  assert(res.temps == 30 and res.tempsIncomplet and res.blocDe.Minage.temps == 15 and res.blocDe.Minage.tempsIncomplet,
    "le cuivre fondu n'a pas de temps : au moins")
  assert(ns.texteTemps(res) == "au moins 30 s" and ns.texteTemps(res.blocDe.Minage) == "au moins 15 s", ns.texteTemps(res))
  assert(ns.dessinArbre(res).groupOf.Minage.label:find(" · au moins 15 s$"), "sur la ligne de l'étape")
  Composants.Choix(p, 2840, "acheter") -- le cuivre acheté : tous les temps connus
  res = ns.projetArbre(p, { unlearned = true })
  assert(res.temps == 30 and not res.tempsIncomplet and ns.texteTemps(res) == "30 s", tostring(ns.texteTemps(res)))
  ns.projetPhase(p, "fabriquer"); ns.compterFabrication(2659); ns.compterFabrication(2659)
  assert(ns.projetArbre(p, { unlearned = true }).temps == 3 * 3 + 15, "il suit les fabrications faites")
  assert(ns.duree(45) == "45 s" and ns.duree(129) == "2 min" and ns.duree(3900) == "1 h 05", ns.duree(3900))
  assert(ns.texteTemps({ temps = 0, tempsIncomplet = true }) == "temps inconnu" and ns.texteTemps({ temps = 0 }) == nil)
  -- Pendant une fabrication : compte à rebours, les secondes de l'incantation en cours en moins, « 2 min 40 s » sous 10 min.
  assert(ns.duree(160, true) == "2 min 40 s" and ns.duree(125, true) == "2 min 05 s" and ns.duree(45, true) == "45 s"
    and ns.duree(700, true) == "12 min", ns.duree(125, true))
  assert(ns.texteTemps({ temps = 180 }, 20) == "2 min 40 s" and ns.texteTemps({ temps = 3 }, 5) == "0 s", ns.texteTemps({ temps = 180 }, 20))
  Composants.Supprimer(p.id)
  -- Une ligne fabrication finie : sa case dit ce qu'elle a fait (en objets) et reste dans son étape.
  p = Composants.NouveauProjet({ name = "Finie", lines = { { recette = 2659, fois = 2 }, { recette = 2657, fois = 3 } } })
  ns.projetPhase(p, "fabriquer"); ns.compterFabrication(2659)
  res = ns.projetArbre(p, { unlearned = true })
  assert(res.caseDe.T1.faites == 2 and res.caseDe.T1.made == 2, "entamée : 2 barres faites, 2 à faire")
  ns.compterFabrication(2659)
  res = ns.projetArbre(p, { unlearned = true })
  local t1 = res.caseDe.T1
  assert(t1.made == 0 and t1.faites == 4 and not res.caseDe.T2.faites, "finie : 4 barres de bronze faites")
  local gr = ns.dessinArbre(res)
  local dedans = false
  for _, n in ipairs(gr.groupOf.Minage.cards) do dedans = dedans or n == t1 end
  assert(t1.band == "Minage" and dedans, "finie : dans son étape (le rectangle du Minage), pas détachée")
  Composants.Supprimer(p.id)
end
print("Composants : temps de fabrication OK")

-- La prochaine fabrication (le bouton d'action en Fabriquer) : celle du projet affiché, tous métiers, dans l'ordre de
-- dépendance ; la première que les sacs permettent. Le projet de la capture du 25/11 : 4 Dory en bronze (8 barres de bronze et
-- 4 catalyseurs chacune), 7 barres de bronze, 13 de cuivre, 9 d'étain et 4 minerais d'étain en sac.
do
  local function prix(pc) return { tiers = { { price = pc, qty = 999 } } } end
  local function nom(id) return (ns.itemLabel(id):gsub("%[(.-)%]", "%1")) end
  local DORY, FLUX = 99100, 2880
  local sacs
  local function poser(s, patron) -- patron : celui de la fonte du bronze, pas apprise
    sacs = s
    donnees({ hv = { [DORY] = prix(100000), [2841] = prix(1000), [3576] = prix(500), [2771] = prix(10), [2840] = prix(300), [FLUX] = prix(10) },
      recettes = {
        [99101] = { name = "Dory en bronze", output = DORY, profession = "Forge", reagents = { { id = 2841, qty = 8 }, { id = FLUX, qty = 4 } } },
        [2659] = { name = "Fonte du bronze", output = 2841, made_min = 2, profession = "Minage", patron = patron, reagents = { { id = 2840, qty = 1 }, { id = 3576, qty = 1 } } },
        [3304] = { name = "Fonte de l'étain", output = 3576, profession = "Minage", reagents = { { id = 2771, qty = 1 } } } },
      sacs = s,
      metiers = { [MOI] = { Minage = { rang = 75, connues = patron and ens({ 3304 }) or ens({ 3304, 2659 }) },
        Forge = { rang = 100, connues = ens({ 99101 }) } } } })
  end
  local faisable, requis = {}, {}
  C_TradeSkillUI = {
    GetRecipeInfo = function() return { learned = true } end,
    GetCraftableCount = function(k) return faisable[k] or 0 end,
    GetRecipeRequirements = function() return requis end,
  }
  C_Item.GetItemCount = function(id) return sacs[id] or 0 end
  local T, C = ns.texteToutFabriquer, ns.texteBouton -- la phrase (la bulle), le libellé du bouton d'action
  poser({ [2841] = 7, [2840] = 13, [3576] = 9, [2771] = 4 })
  local p = Composants.NouveauProjet({ name = "Dory", lines = { { id = DORY, qty = 4 } } })
  -- Aucune fenêtre de métier : d'abord les 4 barres d'étain (le bas de l'arbre), dans la fenêtre du Minage.
  local f = ns.prochaineDuProjet(p, nil)
  assert(f and f.cle == 3304 and f.etat == "ouvrir" and f.n == 4, "d'abord l'étain, fenêtre à ouvrir")
  assert(T(f) == "Ouvrir Minage : 4 × " .. nom(3576), T(f))
  assert(C(f) == "Ouvre Minage", C(f))
  -- Le Minage ouvert, le jeu confirme : on fabrique les 4.
  faisable[3304] = 4
  f = ns.prochaineDuProjet(p, "Minage")
  assert(f.cle == 3304 and f.etat == "pret" and f.n == 4 and T(f) == "Fabriquer 4 × " .. nom(3576), T(f))
  assert(C(f) == nom(3576) .. " ×4", C(f)) -- ce qu'il reste à faire, en objets
  -- Les 4 barres d'étain arrivent : le bronze, 13 fontes de 2 barres.
  poser({ [2841] = 7, [2840] = 13, [3576] = 13 })
  faisable[2659] = 13
  f = ns.prochaineDuProjet(p, "Minage")
  assert(f.cle == 2659 and f.etat == "pret" and f.n == 13 and T(f) == "Fabriquer 26 × " .. nom(2841), T(f))
  assert(f.id == 2841 and C(f) == nom(2841) .. " ×26", C(f)) -- f.id : la case cerclée ; 13 fontes de 2 barres
  -- Le bronze fondu : les Dory, mais le catalyseur manque (à acheter) ; rien n'est proposé.
  poser({ [2841] = 33 })
  f = ns.prochaineDuProjet(p, "Minage")
  assert(f.cle == 99101 and f.etat == "manque" and T(f) == "Il manque " .. nom(FLUX) .. " pour 4 × " .. nom(DORY), T(f))
  assert(C(f) == "Il manque " .. nom(FLUX), C(f))
  -- Acheté : la Forge à ouvrir ; ouverte sans enclume, le jeu le dit ; avec, on fabrique.
  poser({ [2841] = 33, [FLUX] = 16 })
  f = ns.prochaineDuProjet(p, "Minage")
  assert(f.etat == "ouvrir" and T(f) == "Ouvrir Forge : 4 × " .. nom(DORY), T(f))
  -- Sans l'atelier (le jeu le dit, GetRecipeRequirements), même avec les composants : le bouton le dit, rien ne se lance.
  requis, faisable[99101] = { { name = "Lingots", met = true }, { name = "Enclume", met = false } }, 4
  f = ns.prochaineDuProjet(p, "Forge")
  assert(f.cle == 99101 and f.etat == "atelier" and f.atelier == "Enclume", tostring(f.etat))
  assert(C(f) == "Requiert : Enclume", C(f))
  assert(T(f) == "Requiert Enclume pour fabriquer 4 × " .. nom(DORY) .. " : approche-toi de l'atelier (ou prends l'outil)", T(f))
  requis = { { name = "Enclume" } } -- le jeu ne dit pas : rien de deviné
  assert(ns.prochaineDuProjet(p, "Forge").etat == "pret", "met absent : prête")
  requis = {}
  f = ns.prochaineDuProjet(p, "Forge")
  assert(f.etat == "pret" and T(f) == "Fabriquer 4 × " .. nom(DORY), T(f))
  -- Les 4 Dory en sac : tout est fait.
  poser({ [DORY] = 4 })
  local fini
  f, fini = ns.prochaineDuProjet(p, "Forge")
  assert(f == nil and fini and T(f, fini) == "Tout est fabriqué", T(f, fini))
  assert(ns.projetFini(ns.projetArbre(p)), "fini : la ligne du projet le dit")
  -- Sacs vides : rien de proposé, la première fabrication dit ce qui lui manque.
  poser({})
  f = ns.prochaineDuProjet(p, "Minage")
  assert(f.cle == 3304 and f.etat == "manque" and T(f) == "Il manque " .. nom(2771) .. " pour 16 × " .. nom(3576), T(f))
  assert(not ns.projetFini(ns.projetArbre(p)), "pas fini")
  assert(C({ etat = "inconnue", recette = {} }) == "Recette inconnue : ?" and C({ etat = "manque", recette = {} }) == "Il manque un composant")
  assert(C({ etat = "pret", fois = 3, recette = { name = "Enchanter le plastron" } }) == "Enchanter le plastron ×3", "un enchantement : sa recette")
  assert(C(nil) == "Rien à fabriquer")
  -- La recette du bronze pas apprise, son patron dans les sacs : d'abord l'apprendre (le bouton utilise le patron) ;
  -- utilisé, il quitte les sacs et la fabrication revient.
  local PATRON = 99200
  poser({ [2840] = 13, [3576] = 13, [PATRON] = 1 }, PATRON)
  ns.db().options.unlearned = true
  f = ns.prochaineDuProjet(p, "Minage")
  assert(f and f.etat == "apprendre" and f.patron == PATRON and f.id == 2841, tostring(f and f.etat))
  assert(C(f) == "Apprendre : Fonte du bronze" and T(f) == "Apprendre Fonte du bronze avec " .. nom(PATRON), T(f))
  sacs[PATRON] = nil
  assert(ns.prochaineDuProjet(p, "Minage").etat ~= "apprendre", "patron utilisé : l'étape passe")
  ns.db().options.unlearned = nil
  poser({ [2840] = 13, [3576] = 13 })
  -- Un projet vide : rien à fabriquer.
  f, fini = ns.prochaineDuProjet(Composants.NouveauProjet({ name = "Vide" }), nil)
  assert(f == nil and not fini and T(f, fini) == "Rien à fabriquer", T(f, fini))
  assert(not ns.projetFini(ns.projetArbre(Composants.NouveauProjet({ name = "Vide 2" }))), "vide : pas « fini »")
  -- En cours : l'avancement, en objets.
  assert(T(nil, nil, { nom = "Barre de bronze", per = 2, n = 13, fait = 2 }) == "Barre de bronze 4/26…")
  assert(C(nil, { nom = "Barre de bronze", per = 2, n = 13, fait = 2 }) == "Barre de bronze 4/26…")
  -- La barre en crans, un par fabrication ; au-delà de 20, une barre continue (les séparations ne se liraient plus).
  assert(ns.crans(13) == 13 and ns.crans(20) == 20 and ns.crans(21) == 0, "13 fontes : 13 crans ; 21 : aucun")
  -- Le remplissage : les fabrications finies, plus le cran en cours au rythme de l'incantation du jeu (UnitCastingInfo).
  local A, e, gt = ns.avancement, { cle = 2659, n = 13, fait = 4 }, GetTime
  local proche = function(a, b) return math.abs(a - b) < 1e-9 end
  assert(proche(A(e), 4 / 13), "sans incantation : 4 crans pleins")
  GetTime = function() return 10 end
  UnitCastingInfo = function() return "Fonte du bronze", "", nil, 9000, 11000, true, 7, false, 2659 end
  assert(proche(A(e), 4.5 / 13), "à mi-incantation : le 5e cran à moitié, " .. A(e) * 13)
  issecretvalue = function(v) return v == 9000 end
  assert(proche(A(e), 4 / 13), "début secret : le cran se remplit à la fin")
  issecretvalue = function(v) return v == 2659 end
  assert(proche(A(e), 4 / 13), "sort secret : idem")
  issecretvalue = nil
  UnitCastingInfo = function() return "Autre", "", nil, 9000, 11000, false, 7, false, 1234 end
  assert(proche(A(e), 4 / 13), "une autre incantation : pas la nôtre")
  UnitCastingInfo = function() return nil end
  assert(proche(A(e), 4 / 13), "incantation absente")
  -- Le compte à rebours : même source ; sans cast connu, rien.
  UnitCastingInfo = function() return "Fonte du bronze", "", nil, 9000, 11000, true, 7, false, 2659 end
  assert(ns.resteEnCours(e) == nil, "sans cast : pas de compte à rebours")
  e.cast = 3
  local r, ec = ns.resteEnCours(e)
  assert(proche(r, 8.5 * 3) and proche(ec, 1.5), "9 restantes, la 5e à moitié : " .. r .. " s")
  UnitCastingInfo = function() return nil end
  r, ec = ns.resteEnCours(e)
  assert(r == 27 and ec == 0, "entre deux incantations : 9 × 3 s")
  e.fait = 13
  assert(A(e) == 1, "tout fait : pleine")
  GetTime, UnitCastingInfo = gt, nil
  C_TradeSkillUI, C_Item.GetItemCount = nil, function() return 0 end
end
-- Dans un métier, la recette qui devient grise le plus tôt d'abord, quel que soit l'ordre des lignes ; ses composants avant elle.
do
  local TARD, TOT, PIECE, MAT = 99201, 99202, 99203, 2318
  local CUIR = "Travail du cuir"
  local sacs = { [MAT] = 50 }
  local function poser()
    donnees({ hv = { [MAT] = { tiers = { { price = 10, qty = 999 } } } }, sacs = sacs,
      recettes = {
        [99211] = { name = "Tard", output = TARD, profession = CUIR, grey = 125, reagents = { { id = MAT, qty = 2 } } },
        [99212] = { name = "Tôt", output = TOT, profession = CUIR, grey = 100, reagents = { { id = PIECE, qty = 1 } } },
        [99213] = { name = "Pièce", output = PIECE, profession = CUIR, grey = 200, reagents = { { id = MAT, qty = 1 } } } },
      metiers = { [MOI] = { [CUIR] = { rang = 80, connues = ens({ 99211, 99212, 99213 }) } } } })
  end
  local getItemCount = C_Item.GetItemCount
  C_Item.GetItemCount = function(id) return sacs[id] or 0 end
  poser()
  local p = Composants.NouveauProjet({ name = "Gris", lines = { { recette = 99211, fois = 3 }, { recette = 99212, fois = 2 } } })
  local f = ns.prochaineDuProjet(p, nil)
  assert(f.cle == 99213, "la pièce de la plus pressée d'abord : " .. f.cle)
  sacs = { [MAT] = 50, [PIECE] = 2 }
  poser()
  f = ns.prochaineDuProjet(p, nil)
  assert(f.cle == 99212, "la première à devenir grise d'abord : " .. f.cle)
  Composants.Supprimer(p.id)
  C_Item.GetItemCount = getItemCount
end
-- La chance d'un point (100 % en orange, en ligne droite du jaune au gris), l'ordre qui donne le plus de points (jaunes et
-- vertes par le gris, puis orange, grises à la fin), et une recette pas apprise qui n'arrête pas les autres.
do
  local FORGE, MAT = "Forge", 2318
  local rang, max, connues = 60, 75, ens({ 99221, 99222, 99223 })
  local sacs, getItemCount = { [MAT] = 50 }, C_Item.GetItemCount
  C_Item.GetItemCount = function(id) return sacs[id] or 0 end
  C_TradeSkillUI = { GetRecipeInfo = function(k) return { learned = connues[k] or false } end,
    GetCraftableCount = function() return 5 end, GetRecipeRequirements = function() return {} end }
  local function r(nom, objet, level, y, g)
    return { name = nom, output = objet, profession = FORGE, level = level, yellow = y, grey = g, reagents = { { id = MAT, qty = 1 } } }
  end
  local recettes = { [99221] = r("Grise", 99231, 1, 20, 50), [99222] = r("Orange", 99232, 50, 65, 70), [99223] = r("Jaune", 99233, 25, 50, 90) }
  local function poser()
    donnees({ hv = { [MAT] = { tiers = { { price = 10, qty = 999 } } } }, sacs = sacs, recettes = recettes,
      metiers = { [MOI] = { [FORGE] = { rang = rang, max = max, connues = connues } } } })
  end
  poser()
  local p = Composants.NouveauProjet({ name = "Points", lines = { { recette = 99221, fois = 2 }, { recette = 99222, fois = 2 }, { recette = 99223, fois = 2 } } })
  local function suite() -- l'ordre proposé, chaque recette faite à son tour
    local out = {}
    for i = 1, 3 do
      local f = ns.prochaineDuProjet(p, FORGE)
      out[i] = f.recette.name
      p.faites = p.faites or {}
      p.faites[f.cle] = 2
    end
    p.faites = nil
    return table.concat(out, " ")
  end
  assert(suite() == "Jaune Orange Grise", suite())
  assert(ns.texteChance(recettes[99223]) == "75 %" and select(2, ns.chancePoint(recettes[99223])) == "jaune")
  assert(ns.chancePoint(recettes[99222]) == 1 and ns.chancePoint(recettes[99221]) == 0)
  assert(ns.phraseChance(recettes[99223]) == "Un point : 75 % de chance (jaune, Forge 60 ; grise à 90)", ns.phraseChance(recettes[99223]))
  assert(ns.texteBouton(ns.prochaineDuProjet(p, FORGE)):find(" ×2 · point : 75 %", 1, true), ns.texteBouton(ns.prochaineDuProjet(p, FORGE)))
  rang = 67 -- l'orange est passée au jaune et devient grise plus tôt : elle prend la tête
  poser()
  assert(suite() == "Orange Jaune Grise", suite())
  connues[99222] = nil -- pas apprise : celles qu'on sait faire d'abord
  poser()
  assert(ns.prochaineDuProjet(p, FORGE).cle == 99223, "une recette pas apprise n'arrête pas les autres")
  rang = 75
  poser()
  assert(select(2, ns.chancePoint(recettes[99223])) == "plafond" and ns.chancePoint(recettes[99223]) == 0, "métier au maximum : aucun point")
  assert(ns.chancePoint({ profession = "Couture", yellow = 1, grey = 2 }) == nil and ns.chancePoint({ profession = FORGE }) == nil, "inconnue : rien de deviné")
  Composants.Supprimer(p.id)
  C_TradeSkillUI, C_Item.GetItemCount = nil, getItemCount
end
-- Les passe-partout et les éperons (en jeu, 28/12) : les silex en sac couvrent les passe-partout, ils passent avant les silex des
-- éperons, qui ne s'apprennent qu'à 210 (« à 210 », pas « 100 % »).
do
  local FORGE, PIERRE, SILEX = "Forge", 2318, 99241
  local sacs, connues, getItemCount = { [PIERRE] = 500, [SILEX] = 18 }, ens({ 99251, 99252 }), C_Item.GetItemCount
  C_Item.GetItemCount = function(id) return sacs[id] or 0 end
  local function r(nom, objet, level, y, g, id, qty)
    return { name = nom, output = objet, profession = FORGE, level = level, yellow = y, grey = g, reagents = { { id = id, qty = qty } } }
  end
  local recettes = { [99251] = r("Silex", SILEX, 175, 175, 185, PIERRE, 4), [99252] = r("Passe-partout", 99242, 175, 175, 195, SILEX, 1),
    [99253] = r("Éperons", 99243, 210, 230, 250, SILEX, 3) }
  local function poser()
    donnees({ hv = { [PIERRE] = { tiers = { { price = 10, qty = 9999 } } } }, sacs = sacs, recettes = recettes,
      metiers = { [MOI] = { [FORGE] = { rang = 187, max = 225, connues = connues } } } })
  end
  poser()
  local p = Composants.NouveauProjet({ name = "Silex", lines = { { recette = 99252, fois = 18 }, { recette = 99253, fois = 14 } } })
  assert(ns.prochaineDuProjet(p, nil).cle == 99252, "les silex en sac couvrent les passe-partout : eux d'abord")
  sacs[SILEX] = 17
  poser()
  assert(ns.prochaineDuProjet(p, nil).cle == 99251, "il en manque un : les silex")
  assert(ns.texteChance(recettes[99253], 99253) == "à 210" and select(2, ns.chancePoint(recettes[99253], 99253)) == "tard")
  assert(ns.phraseChance(recettes[99253], 99253) == "Pas encore : s'apprend à Forge 210 (tu es à 187)")
  connues[99253] = true -- déjà apprise : le jeu a raison contre la réserve
  poser()
  assert(ns.texteChance(recettes[99253], 99253) == "100 %")
  Composants.Supprimer(p.id)
  C_Item.GetItemCount = getItemCount
end
print("Composants : la prochaine fabrication du projet affiché, le bouton d'action OK")

-- Changer de métier le moins possible : une Gourde (Forge) qui demande une boucle en fer (Forge, des barres de fer) et des
-- barres de bronze (cuivre + étain). Toutes les fontes d'abord, puis la Forge ; la fenêtre ouverte garde la main tant
-- qu'elle a de quoi faire.
do
  local function prix(pc) return { tiers = { { price = pc, qty = 999 } } } end
  local GOURDE, BOUCLE = 99300, 7071
  local sacs
  local function poser(s)
    sacs = s
    donnees({ hv = { [GOURDE] = prix(900000), [BOUCLE] = prix(50000), [3575] = prix(20000), [2841] = prix(20000), [2840] = prix(20000),
        [3576] = prix(20000), [2772] = prix(10), [2770] = prix(10), [2771] = prix(10) },
      recettes = {
        [99301] = { name = "Gourde", output = GOURDE, profession = "Forge", reagents = { { id = BOUCLE, qty = 1 }, { id = 2841, qty = 2 } } },
        [8768] = { name = "Boucle en fer", output = BOUCLE, profession = "Forge", reagents = { { id = 3575, qty = 1 } } },
        [3307] = { name = "Fonte du fer", output = 3575, profession = "Minage", reagents = { { id = 2772, qty = 1 } } },
        [2659] = { name = "Fonte du bronze", output = 2841, made_min = 2, profession = "Minage", reagents = { { id = 2840, qty = 1 }, { id = 3576, qty = 1 } } },
        [2657] = { name = "Fonte du cuivre", output = 2840, profession = "Minage", reagents = { { id = 2770, qty = 1 } } },
        [3304] = { name = "Fonte de l'étain", output = 3576, profession = "Minage", reagents = { { id = 2771, qty = 1 } } } },
      sacs = s,
      metiers = { [MOI] = { Minage = { rang = 75, connues = ens({ 3307, 2659, 2657, 3304 }) },
        Forge = { rang = 100, connues = ens({ 99301, 8768 }) } } } })
  end
  C_TradeSkillUI = {
    GetRecipeInfo = function() return { learned = true } end,
    GetCraftableCount = function() return 1 end,
    GetRecipeRequirements = function() return {} end,
  }
  C_Item.GetItemCount = function(id) return sacs[id] or 0 end
  local p = Composants.NouveauProjet({ name = "Gourde", lines = { { id = GOURDE, qty = 1 } } })
  -- Le fer fondu, la boucle est faisable, mais il reste du minerai : on fond tout avant de passer à la Forge.
  poser({ [3575] = 1, [2770] = 1, [2771] = 1 })
  local f = ns.prochaineDuProjet(p, nil)
  assert(f and f.recette.profession == "Minage", "le minage d'abord, pas " .. tostring(f and f.recette.name))
  f = ns.prochaineDuProjet(p, "Minage")
  assert(f.recette.profession == "Minage" and f.etat == "pret", "Minage ouvert : on y reste")
  -- La Forge ouverte, la boucle faisable : on la fait là plutôt que de rouvrir le Minage.
  f = ns.prochaineDuProjet(p, "Forge")
  assert(f.cle == 8768 and f.etat == "pret", "Forge ouverte : la boucle, " .. tostring(f.recette.name))
  C_TradeSkillUI, C_Item.GetItemCount = nil, function() return 0 end
end
print("Composants : un métier à la fois OK")

-- La Lettre du projet (CONTEXT.md, #49) : 4 Dory en bronze (Forge : 8 barres de bronze et 4 catalyseurs chacune) et 2 barres
-- d'étain à fondre (Minage). Le personnage connecté a le Minage ; la Forge, Bélégar (150) et Zoé (100). Les sacs sont
-- donnés par emplacement : { { objet, nombre }, … }.
do
  local function prix(pc) return { tiers = { { price = pc, qty = 999 } } } end
  local DORY, FLUX, PATRON = 99100, 2880, 99200
  local BEL, ZOE = "Player-6942-00000BE1", "Player-6942-0000020E"
  local sacs
  -- o.patron : celui des Dory, dans la base, recette que personne ne connaît ; o.zoe : 5 bronzes dans les sacs de Zoé ;
  -- o.sansMetier : aucun métier relevé pour le personnage connecté.
  local function poser(emplacements, courrierBel, forge, o)
    o = o or {}
    sacs = {}
    for _, e in ipairs(emplacements) do sacs[e[1]] = (sacs[e[1]] or 0) + e[2] end
    local chezBel = {}
    for _, it in ipairs(courrierBel or {}) do chezBel[it.id] = { courrier = it.count } end
    local forgerons = forge ~= false
    donnees({ hv = { [DORY] = prix(100000), [2841] = prix(1000), [3576] = prix(500), [2771] = prix(10), [FLUX] = prix(10) },
      recettes = {
        [99101] = { name = "Dory en bronze", output = DORY, profession = "Forge", patron = o.patron, reagents = { { id = 2841, qty = 8 }, { id = FLUX, qty = 4 } } },
        [3304] = { name = "Fonte de l'étain", output = 3576, profession = "Minage", reagents = { { id = 2771, qty = 1 } } } },
      personnages = forgerons and { [ZOE] = { nom = "Zoé Dupont" }, [BEL] = { nom = "Bélégar Dupont" } } or nil,
      metiers = { [MOI] = not o.sansMetier and { Minage = { rang = 75, connues = ens({ 3304 }) } } or nil,
        [ZOE] = forgerons and { Forge = { rang = 100, connues = {} } } or nil,
        [BEL] = forgerons and { Forge = { rang = 150, connues = o.patron and {} or ens({ 99101 }) } } or nil },
      inventaires = { [BEL] = forgerons and chezBel or nil, [ZOE] = forgerons and o.zoe and { [2841] = { sacs = 5 } } or nil } })
    -- Mes sacs par emplacement, lus à l'instant (le jeu) : après l'adapter, qui les poserait un objet par emplacement.
    C_Container.GetContainerNumSlots = function(sac) return sac == 0 and #emplacements or 0 end
    C_Container.GetContainerItemInfo = function(sac, e) return sac == 0 and emplacements[e] and { itemID = emplacements[e][1],
      stackCount = emplacements[e][2], hyperlink = "|Hitem:" .. emplacements[e][1] .. "|h" } or nil end -- le lien : la sonde du socle
  end
  C_TradeSkillUI = { GetRecipeInfo = function() return { learned = true } end, GetCraftableCount = function() return 1 end,
    GetRecipeRequirements = function() return {} end }
  C_Item.GetItemCount = function(id) return sacs[id] or 0 end
  local C, T = ns.texteBouton, ns.texteToutFabriquer
  local function pieces(l) -- « objet×nombre/pile » de chaque pièce d'une lettre
    local t = {}
    for i, x in ipairs(l) do t[i] = ("%d×%d/%d"):format(x.id, x.n, x.pile) end
    return table.concat(t, " ")
  end
  -- Deux métiers : la Forge vient d'abord dans l'ordre de l'arbre, mais la fonte, du métier que le personnage a, passe avant.
  poser({ { 2841, 20 }, { 2841, 20 }, { FLUX, 20 }, { 2771, 2 } })
  local p = Composants.NouveauProjet({ name = "Dory", lines = { { id = DORY, qty = 4 }, { id = 3576, qty = 2 } } })
  local f = ns.prochaineDuProjet(p, nil)
  assert(f.cle == 3304 and f.etat == "ouvrir" and C(f) == "Ouvre Minage", "le métier que j'ai d'abord : " .. C(f))
  -- L'étain fondu : reste la Forge, que je n'ai pas. La lettre pour Bélégar (niveau le plus haut) : les quantités exactes
  -- (32 bronzes = une pile entière et 12 coupés dans l'autre, 16 catalyseurs sur 20), sans les barres d'étain, objet du projet.
  poser({ { 2841, 20 }, { 2841, 20 }, { FLUX, 20 }, { 3576, 2 } })
  f = ns.prochaineDuProjet(p, nil)
  assert(f.cle == 99101 and f.etat == "lettre" and f.a.name == "Bélégar Dupont" and not f.suivante, tostring(f.etat))
  assert(#f.lettres == 1 and pieces(f.lettres[1]) == "2841×20/20 2841×12/20 2880×16/20", pieces(f.lettres[1]))
  assert(f.lettres[1][2].sac == 0 and f.lettres[1][2].emplacement == 2, "la pièce dit son emplacement de sac")
  assert(C(f, nil, true) == "Préparer la lettre pour Bélégar", C(f, nil, true))
  assert(C(f, nil, false) == "À envoyer à Bélégar (boîte aux lettres)", C(f, nil, false))
  assert(C(f, nil, true, "2 pièces non jointes") == "2 pièces non jointes", "ce qui n'a pas pu être joint, sur le bouton")
  assert(T(f) == "Lettre du projet pour Bélégar Dupont, qui a la Forge : 3 pièces jointes", T(f))
  -- Une ligne incomplète part avec ce qu'il y a (10 catalyseurs sur 16).
  poser({ { 2841, 20 }, { 2841, 20 }, { FLUX, 10 } })
  f = ns.prochaineDuProjet(p, nil)
  assert(f.etat == "lettre" and pieces(f.lettres[1]) == "2841×20/20 2841×12/20 2880×10/10", pieces(f.lettres[1]))
  -- Le patron d'une recette du projet, dans les sacs : joint, pas « Apprendre » (je n'ai pas la Forge), même si personne
  -- ne connaît encore la recette.
  poser({ { 2841, 32 }, { FLUX, 16 }, { PATRON, 1 } }, nil, nil, { patron = PATRON })
  ns.db().options.unlearned = true
  f = ns.prochaineDuProjet(p, nil)
  assert(f.etat == "lettre" and pieces(f.lettres[1]) == "2841×32/32 2880×16/16 99200×1/1", f.etat .. " " .. tostring(f.lettres and #f.lettres))
  ns.db().options.unlearned = nil
  -- Une lettre partie (20 bronzes au courrier de Bélégar, mis par le socle à l'envoi), il reste des pièces : la suivante.
  poser({ { 2841, 12 }, { FLUX, 16 } }, { { id = 2841, count = 20 } })
  f = ns.prochaineDuProjet(p, nil)
  assert(f.etat == "lettre" and f.suivante and pieces(f.lettres[1]) == "2841×12/12 2880×16/16", pieces(f.lettres[1]))
  assert(C(f, nil, true) == "Préparer la lettre pour Bélégar", "son propre stock ne fait pas une lettre partie : " .. C(f, nil, true))
  f.partie = true -- une lettre de ce projet est partie depuis le chargement (Fabriquer.lua, parties)
  assert(C(f, nil, true) == "Lettre suivante pour Bélégar", C(f, nil, true))
  -- Tout est parti : plus rien du projet dans les sacs, et rien à racheter (les pièces sont chez « autres persos »).
  poser({ { 3576, 2 } }, { { id = 2841, count = 32 }, { id = FLUX, count = 16 } })
  f = ns.prochaineDuProjet(p, nil)
  assert(f.etat == "envoye" and C(f, nil, true) == "Envoyé à Bélégar" and C(f) == "Envoyé à Bélégar", f.etat)
  local besoins = ns.besoinsArbre(p)
  assert(besoins.caseDe.I2841.need == 0 and besoins.caseDe.I2841.have[4] == 32 and besoins.caseDe["I" .. FLUX].need == 0, "envoyé : rien à racheter")
  -- Un surplus dans les sacs (un lot de négoce de 100 bronzes) ne repart pas : Bélégar a déjà tout, rien à lui envoyer ;
  -- il en a 20 : seulement les 12 qui lui manquent, coupés dans le lot.
  poser({ { 2841, 100 }, { 3576, 2 } }, { { id = 2841, count = 32 }, { id = FLUX, count = 16 } })
  f = ns.prochaineDuProjet(p, nil)
  assert(f.etat == "envoye" and #f.lettres == 0, "surplus en sac, tout chez lui : " .. tostring(f.etat))
  poser({ { 2841, 100 }, { FLUX, 50 } }, { { id = 2841, count = 20 }, { id = FLUX, count = 16 } })
  f = ns.prochaineDuProjet(p, nil)
  assert(f.etat == "lettre" and f.suivante and pieces(f.lettres[1]) == "2841×12/100", pieces(f.lettres[1]))
  -- Rien dans les sacs ni chez lui : comme avant, ce qui manque ; ce qu'un troisième personnage détient (Zoé, 5 bronzes)
  -- n'est pas « envoyé à Bélégar ».
  poser({})
  f = ns.prochaineDuProjet(p, nil)
  assert(f.etat == "manque" and C(f):find("^Il manque "), C(f))
  poser({}, nil, nil, { zoe = true })
  f = ns.prochaineDuProjet(p, nil)
  assert(f.etat == "manque" and not f.suivante, "un troisième personnage : " .. tostring(f.etat))
  poser({ { 2841, 32 }, { FLUX, 16 } }, nil, nil, { zoe = true })
  f = ns.prochaineDuProjet(p, nil)
  assert(f.etat == "lettre" and not f.suivante and C(f, nil, true) == "Préparer la lettre pour Bélégar", "pas « Lettre suivante » : " .. C(f, nil, true))
  -- Aucun métier relevé pour le personnage connecté : rien n'est déduit, comme avant (« Ouvre Forge »), ni lettre ni « Personne ».
  poser({ { 2841, 32 }, { FLUX, 16 } }, nil, nil, { zoe = true, sansMetier = true })
  f = ns.prochaineDuProjet(p, nil)
  assert(f.etat == "ouvrir" and C(f) == "Ouvre Forge", "aucun métier relevé : " .. C(f))
  -- Aucun de mes personnages n'a la Forge (la recette, que personne ne connaît, entre dans l'arbre par l'option).
  poser({ { 2841, 32 }, { FLUX, 16 } }, nil, false)
  ns.db().options.unlearned = true
  f = ns.prochaineDuProjet(p, nil)
  ns.db().options.unlearned = nil
  assert(f.etat == "personne" and C(f, nil, true) == "Personne n'a la Forge", C(f))
  assert(C({ etat = "personne", recette = { profession = "Alchimie" } }) == "Personne n'a l'Alchimie")
  assert(C({ etat = "personne", recette = { profession = "Minage" } }) == "Personne n'a le Minage")
  -- Le destinataire : le niveau le plus haut, le personnage connecté exclu ; personne : nil. Du même royaume, de la même
  -- faction quand les fiches la donnent, et jamais un personnage sans nom lisible (« ? »).
  local D = ns.destinataireLettre
  local artisans = { { key = "moi", ranks = { Forge = 300 } }, { key = "z", ranks = { Forge = 100 } }, { key = "b", ranks = { Forge = 150, Minage = 1 } } }
  assert(D("Forge", artisans, "moi").key == "b" and D("Minage", artisans, "b") == nil and D("Couture", artisans, "moi") == nil)
  artisans = { { key = "Player-6942-01", name = "Moi Dupont", ranks = {} }, { key = "Player-7000-02", name = "Ailleurs Dupont", ranks = { Forge = 300 } },
    { key = "Player-6942-03", name = "?", ranks = { Forge = 250 } }, { key = "Player-6942-04", name = "Horde Dupont", ranks = { Forge = 200 } },
    { key = "Player-6942-05", name = "Zoé Dupont", ranks = { Forge = 100 } } }
  local factions = { ["Player-6942-01"] = "Alliance", ["Player-6942-04"] = "Horde" } -- Zoé : fiche sans faction, gardée
  assert(D("Forge", artisans, "Player-6942-01", factions).name == "Zoé Dupont", "autre royaume, sans nom, autre faction : écartés")
  assert(D("Forge", artisans, "Player-6942-01").name == "Horde Dupont", "faction inconnue : pas de tri")
  -- La découpe : une quantité qui dépasse une pile prend plusieurs pièces jointes, 12 par lettre (30 objets en piles de 2,
  -- plus une de 5 dont 2 pris : 15 pièces, 12 + 3).
  local piles = {}
  for i = 1, 14 do piles[i] = { sac = 1, emplacement = i, id = 7, count = 2 } end
  piles[15] = { sac = 2, emplacement = 1, id = 7, count = 5 }
  piles[16] = { sac = 2, emplacement = 2, id = 8, count = 9 } -- pas du projet : reste là
  local case = { kind = "item", id = 7, qty = 30, have = { 30, 0, 0, 0 }, made = 0 }
  local l, detient = ns.contenuLettre({ cases = { case } }, piles)
  assert(#l == 2 and #l[1] == 12 and #l[2] == 3 and pieces({ l[2][3] }) == "7×2/5" and l[2][3].sac == 2 and not detient, "découpe à 12")
  -- Ce qui manque au destinataire seulement (il en a 26 sur 30 : 4), et rien d'une case confiée à un autre (horsBesoins).
  l, detient = ns.contenuLettre({ cases = { case } }, piles, { [7] = 26 })
  assert(#l == 1 and pieces(l[1]) == "7×2/2 7×2/2" and detient, "borné par ce qui lui manque")
  l = ns.contenuLettre({ cases = { case }, horsBesoins = { [case] = 30 } }, piles)
  assert(#l == 0, "case confiée : ne part pas")
  -- La pose dans la lettre du jeu : sans ses appels, un message, jamais d'erreur.
  local rates, raison
  local function ouverte() return true end
  local function fin(n, r) rates, raison = #n, r end
  ns.poserLettre("Bélégar Dupont", "Dory", { {}, {} }, ouverte, fin)
  assert(rates == 2 and raison == "Lettre du jeu introuvable", tostring(raison))
  -- Avec : « À : » et le sujet, puis pièce après pièce, la pile relue, au curseur (entière ou coupée), posée dans un
  -- emplacement libre, relue. Jamais d'envoi.
  local journal, curseur, jointes, apres = {}, nil, {}, C_Timer.After
  local function champ(nom) return { SetText = function(_, t) journal[#journal + 1] = nom .. "=" .. t end } end
  local emplacements = { { 2841, 20 }, { 2841, 20 }, { FLUX, 1 }, { 7, 3 }, { 9, 4 }, { 10, 1 } } -- le sac 0, à l'instant de la pose
  SendMailNameEditBox, SendMailSubjectEditBox = champ("à"), champ("sujet")
  MailFrameTab_OnClick = function(_, i) journal[#journal + 1] = "onglet " .. i end
  -- Les sacs comme en jeu (30/11) : une part coupée au curseur garde sa pile d'origine ; lâchée dans un emplacement libre,
  -- elle y est ; posée telle quelle dans une pièce jointe, c'est la pile ENTIÈRE qui est jointe.
  C_Container.GetContainerNumSlots = function(sac) return sac == 0 and 8 or 0 end
  C_Container.GetContainerItemInfo = function(_, e) return emplacements[e] and { itemID = emplacements[e][1], stackCount = emplacements[e][2] } end
  C_Container.PickupContainerItem = function(_, e)
    if curseur and not emplacements[e] then -- lâcher la part dans un emplacement libre
      emplacements[e] = { curseur[1], curseur[2] }
      if curseur.de then emplacements[curseur.de][2] = emplacements[curseur.de][2] - curseur[2] end
      curseur = nil
    else
      curseur = { emplacements[e][1], emplacements[e][2] }
    end
  end
  C_Container.SplitContainerItem = function(_, e, n) curseur = { emplacements[e][1], n, de = e } end
  ClickSendMailItemButton = function(i, retire)
    if retire then jointes[i] = nil
    elseif curseur and curseur[1] ~= FLUX then -- le catalyseur : refusé
      jointes[i], curseur = { curseur[1], curseur.de and emplacements[curseur.de][2] or curseur[2] }, nil
    end
  end
  GetSendMailItem = function(i) if jointes[i] then return "objet", jointes[i][1], 134, jointes[i][2] end end
  CursorHasItem = function() return curseur ~= nil end
  ClearCursor = function() curseur = nil end
  SendMail = function() error("Composants n'envoie jamais") end
  C_Timer.After = function(_, fn) fn() end
  jointes[1] = { 1, 1 } -- un emplacement de pièce jointe déjà pris : les libres seulement
  local function piece(e, id, n, pile) return { sac = 0, emplacement = e, id = id, n = n, pile = pile } end
  ns.poserLettre("Bélégar Dupont", "Dory", {
    piece(1, 2841, 20, 20), -- pile entière
    piece(2, 2841, 12, 20), -- pile coupée
    piece(3, FLUX, 1, 1),   -- refusée par le jeu : elle reste au curseur, vidé
    piece(4, 7, 5, 5),      -- l'emplacement a changé depuis le calcul (3 au lieu de 5) : pas prise
    piece(5, 9, 2, 4),      -- pile coupée : la part passe par un emplacement de sac libre
    piece(6, 10, 1, 1),     -- dans l'emplacement libre suivant
  }, ouverte, fin)
  assert(table.concat(journal, " ; ") == "onglet 2 ; à=Bélégar Dupont ; sujet=Dory", table.concat(journal, " ; "))
  local function jointe(i) return jointes[i] and jointes[i][1] .. "×" .. jointes[i][2] end
  assert(jointe(2) == "2841×20" and jointe(3) == "2841×12" and jointe(4) == "9×2" and jointe(5) == "10×1" and curseur == nil,
    "pile entière, piles coupées (jamais la pile entière), la dernière : " .. tostring(jointe(3)) .. " " .. tostring(jointe(4)))
  assert(emplacements[2][2] == 8 and emplacements[5][2] == 2, "le reste des piles coupées est resté dans les sacs")
  assert(rates == 2 and raison == nil, "deux pièces non jointes : " .. tostring(rates))
  -- Sans emplacement de sac libre, une pile à couper ne part pas (et rien d'autre à sa place).
  emplacements[9], jointes = nil, {}
  for e = 1, 8 do emplacements[e] = emplacements[e] or { 1, 1 } end
  emplacements[1] = { 2841, 20 }
  ns.poserLettre("Bélégar Dupont", "Dory", { piece(1, 2841, 12, 20) }, ouverte, fin)
  assert(rates == 1 and not next(jointes) and emplacements[1][2] == 20, "sacs pleins : la pile à couper reste entière")
  emplacements = { { 2841, 20 }, { 2841, 20 }, { FLUX, 1 }, { 7, 3 }, { 9, 4 }, { 10, 1 } }
  -- La boîte se ferme pendant la pose, ou une nouvelle pose commence : elle s'arrête, curseur vidé, sans rappeler fin.
  local file = {}
  C_Timer.After = function(_, fn) file[#file + 1] = fn end
  local la = true
  jointes, rates = {}, nil
  ns.poserLettre("Bélégar Dupont", "Dory", { piece(1, 2841, 20, 20), piece(2, 2841, 12, 20) }, function() return la end, fin)
  la, curseur = false, { 1, 1 }
  table.remove(file, 1)()
  assert(#file == 0 and curseur == nil and jointes[2] == nil and rates == nil, "boîte fermée : plus rien n'est pris")
  jointes = {}
  ns.poserLettre("Bélégar Dupont", "Dory", { piece(1, 2841, 20, 20), piece(2, 2841, 12, 20) }, ouverte, fin)
  local ancienne = table.remove(file, 1)
  ns.poserLettre("Bélégar Dupont", "Dory", { piece(6, 10, 1, 1) }, ouverte, fin)
  ancienne()
  assert(#file == 1 and jointe(2) == "10×1" and jointes[3] == nil and rates == nil, "nouvelle pose : l'ancienne s'arrête, sa 2e pièce n'est pas prise")
  table.remove(file, 1)()
  assert(rates == 0, "la nouvelle finit")
  for i = 1, 12 do jointes[i] = { 1, 1 } end
  ns.poserLettre("Bélégar Dupont", "Dory", { {} }, ouverte, fin)
  assert(rates == 1 and raison == "Lettre pleine : clique Envoyer", tostring(raison))
  SendMailNameEditBox, SendMailSubjectEditBox, MailFrameTab_OnClick, ClickSendMailItemButton = nil, nil, nil, nil
  GetSendMailItem, CursorHasItem, ClearCursor, SendMail, C_Timer.After = nil, nil, nil, nil, apres
  Composants.Supprimer(p.id)
  C_TradeSkillUI, C_Item.GetItemCount = nil, function() return 0 end
  AC.remettre() -- les sacs du jeu rendus
end
print("Composants : la Lettre du projet (destinataire, contenu, découpe à 12, libellés, pose) OK")

-- L'infobulle des objets (#16) : « Utilisé dans » (les projets dont l'arbre le demande) et « Fabriqué par » (mes persos qui
-- connaissent une recette qui le fabrique), rien pour un objet qui n'entre dans rien ; le cache suit les projets.
do
  local ALT = "Player-6942-00000A17"
  local function prix(pc) return { tiers = { { price = pc, qty = 999 } } } end
  donnees({ hv = { [2840] = prix(100), [3576] = prix(10), [2770] = prix(2), [2841] = prix(1000) },
    recettes = {
      [2659] = { name = "Fonte du bronze", output = 2841, made_min = 2, profession = "Minage", reagents = { { id = 2840, qty = 1 }, { id = 3576, qty = 1 } } },
      [2657] = { name = "Fonte du cuivre", output = 2840, profession = "Minage", reagents = { { id = 2770, qty = 1 } } } },
    personnages = { [ALT] = { nom = "Alt Dupont" } },
    metiers = { [ALT] = { Minage = { rang = 75, connues = ens({ 2659 }) } }, [MOI] = { Minage = { rang = 75, connues = ens({ 2657 }) } } } })
  local avant = ns.db().projets
  ns.db().projets = {} -- les projets des tests précédents rendus à la fin
  local p = Composants.NouveauProjet({ name = "Armure en bronze", lines = { { id = 2841, qty = 4 } } })
  local function texte(id) return table.concat(ns.lignesInfobulle(id), " | ") end
  assert(texte(2841):find("Utilisé dans : [^|]*Armure en bronze") and texte(2841):find("Fabriqué par : Alt$"), texte(2841))
  assert(texte(2770):find("Armure en bronze") and not texte(2770):find("Fabriqué par"), "le minerai : dans l'arbre, personne ne le fabrique")
  assert(texte(2840):find("Fabriqué par : Moi$"), texte(2840))
  assert(#ns.lignesInfobulle(99999) == 0, "un objet qui n'entre dans rien : aucune ligne")
  -- Le projet change (son nom, ses lignes) : le cache suit, par le signal des projets.
  Composants.Renommer(p, "Cuirasse")
  assert(texte(2841):find("Cuirasse") and not texte(2841):find("Armure en bronze"), texte(2841))
  Composants.Supprimer(p.id)
  assert(not texte(2770):find("Cuirasse"), "projet supprimé : plus dans l'infobulle")
  -- Au-delà de 3 projets : les 3 premiers, puis « +N ».
  for i = 1, 5 do Composants.NouveauProjet({ name = "P" .. i, lines = { { id = 2770, qty = 1 } } }) end
  assert(texte(2770) == "Utilisé dans : P1, P2, P3 +2", texte(2770))
  ns.db().projets = avant
end
print("Composants : infobulle des objets OK")

-- Les Transformations (CONTEXT.md, #37) : ce que les matières des sacs du personnage connecté rapportent de plus, transformées
-- (fontes, rouleaux d'étoffe, peaux traitées) avec les recettes qu'il connaît, que vendues telles quelles ; une vente = le prix
-- le plus bas de l'HV, moins la part de l'HV (5 %) et le dépôt (ici, aucune revente au marchand : rien) ; les ingrédients en
-- plus au prix d'achat, même dans les sacs. Le calcul rend une Fabrication par bout de chaîne ; l'arbre fait le reste.
do
  local function prix(pc) return { min = pc, tiers = { { price = pc, qty = 999 } } } end
  local RECETTES = {
    [2657] = { name = "Fonte du cuivre", output = 2840, profession = "Minage", reagents = { { id = 2770, qty = 1 } } },
    [3304] = { name = "Fonte de l'étain", output = 3576, profession = "Minage", reagents = { { id = 2771, qty = 1 } } },
    [2659] = { name = "Fonte du bronze", output = 2841, made_min = 2, profession = "Minage", reagents = { { id = 2840, qty = 1 }, { id = 3576, qty = 1 } } },
    [3307] = { name = "Fonte du fer", output = 3575, profession = "Minage", reagents = { { id = 2772, qty = 1 } } },
    [3569] = { name = "Fonte de l'acier", output = 3859, profession = "Minage", reagents = { { id = 3575, qty = 1 }, { id = 3857, qty = 1 } } },
    [3816] = { name = "Peau légère traitée", output = 4231, profession = "Travail du cuir", reagents = { { id = 783, qty = 1 }, { id = 4289, qty = 1 } } },
    [11479] = { name = "Transmutation : fer en or", output = 3577, profession = "Alchimie", reagents = { { id = 3575, qty = 1 } } },
    [2660] = { name = "Pierre à aiguiser brute", output = 2862, profession = "Forge", reagents = { { id = 2835, qty = 1 } } },
    [3320] = { name = "Silex à aiguiser brut", output = 3470, profession = "Forge", reagents = { { id = 2835, qty = 2 } } },
    [2668] = { name = "Jambières grossières en bronze", output = 2865, profession = "Forge", reagents = { { id = 2835, qty = 1 } } },
  }
  local MARCHANDS = { [3857] = 500, [4289] = 50 } -- charbon, sel
  local ALT = "Player-6942-00000A17"
  local function poser(hv, sacs, connues, alt) -- alt : les recettes connues d'un autre perso
    local t = {}
    for id, pc in pairs(hv) do t[id] = prix(pc) end
    donnees({ hv = t, recettes = RECETTES, sacs = sacs, marchands = MARCHANDS, personnages = alt and { [ALT] = { nom = "Alt Dupont" } },
      metiers = { [MOI] = { Minage = { rang = 300, connues = ens(connues) } }, [ALT] = alt and { Minage = { rang = 300, connues = ens(alt) } } } })
    return ns.calculTransformations()
  end
  local function lignes(r)
    local t = {}
    for _, l in ipairs(r.lignes) do t[#t + 1] = l.recette .. "×" .. l.fois end
    return table.concat(t, " ")
  end
  -- Une ligne simple : 58 minerais de fer, la barre plus chère que le minerai, part de l'HV déduite.
  local r = poser({ [2772] = 100, [3575] = 200 }, { [2772] = 58 }, { 3307 })
  assert(lignes(r) == "3307×58", lignes(r))
  assert(r.gain == 58 * (190 - 95), "gain : " .. r.gain)
  -- L'entrée : ouverte, recalculée (une ligne retirée revient) ; Lancer en fait « Transformations <date> » et une entrée vide
  -- la remplace ; le Brouillon n'est pas touché.
  local brouillon = ns.brouillon()
  brouillon.lines = { { id = 2841, qty = 3 } }
  local tr = ns.ouvrirPassage("transformations")
  assert(ns.estPassage(tr) == "transformations" and ns.projetCourant() == tr and #tr.lines == 1 and tr.lines[1].fois == 58, "ouverte, recalculée")
  for _, q in ipairs(Composants.Projets()) do assert(q ~= tr, "l'entrée dans la liste des projets") end
  -- Son « rapporte » (Valeur à l'HV) compte le minerai pris dans les sacs à sa vente : le gain de la transformation, moins
  -- le dépôt minimal d'1 pc (la revente au marchand vaut 0 ici).
  local va = ns.projetArbre(tr, { bags = true })
  assert(va.rapporte == r.gain - 1, "rapporte = gain de transformation : " .. tostring(va.rapporte) .. " / " .. r.gain)
  ns.projetRetirer(tr, 1)
  assert(#tr.lines == 0 and #ns.ouvrirPassage("transformations").lines == 1, "une ligne retirée revient")
  local lancee = ns.lancer(tr)
  assert(lancee.name == "Transformations " .. os.date("%d/%m") and ns.phase(lancee) == "reunir" and lancee.lines[1].recette == 3307, lancee.name)
  assert(#tr.lines == 0 and #brouillon.lines == 1 and brouillon.lines[1].id == 2841, "entrée vidée, Brouillon intact")
  Composants.Supprimer(lancee.id)
  ns.viderBrouillon()
  -- Le minerai plus cher que la barre : rien ; un objet de la chaîne sans prix : rien.
  assert(lignes(poser({ [2772] = 300, [3575] = 200 }, { [2772] = 58 }, { 3307 })) == "", "minerai plus cher : rien")
  assert(lignes(poser({ [2772] = 100 }, { [2772] = 58 }, { 3307 })) == "", "barre sans prix : rien")
  r = poser({ [3575] = 200 }, { [2772] = 58 }, { 3307 })
  assert(lignes(r) == "" and r.gain == 0, "minerai sans prix : rien")
  -- Recette que le personnage connecté ne connaît pas (un autre perso, si) : rien.
  r = poser({ [2772] = 100, [3575] = 200 }, { [2772] = 58 }, {}, { 3307 })
  assert(lignes(r) == "", "recette d'un autre perso : rien")
  -- Pas une transformation (une transmutation), même rentable : rien.
  donnees({ hv = { [3575] = prix(10), [3577] = prix(5000) }, recettes = RECETTES, sacs = { [3575] = 5 }, marchands = MARCHANDS,
    metiers = { [MOI] = { Alchimie = { rang = 300, connues = ens({ 11479 }) } } } })
  assert(#ns.calculTransformations().lignes == 0, "une transmutation n'est pas une transformation")

  -- La Forge : pierres à aiguiser et silex en sont (au meilleur gain par pierre), pas les jambières (même faites de pierre).
  local PIERRES = { 2660, 3320, 2668 }
  assert(lignes(poser({ [2835] = 10, [2862] = 30, [3470] = 50, [2865] = 9999 }, { [2835] = 20 }, PIERRES)) == "2660×20",
    "pierre à aiguiser : 28,5 par pierre contre 23,75 en silex")
  assert(lignes(poser({ [2835] = 10, [2862] = 30, [3470] = 100, [2865] = 9999 }, { [2835] = 20 }, PIERRES)) == "3320×10",
    "silex : deux pierres chacun")

  -- Chaîne : cuivre et étain dans les sacs, le bronze rapporte plus que les barres → une Fabrication, Fonte du bronze ; l'arbre
  -- y met Fonte du cuivre et Fonte de l'étain dans les bonnes quantités, avant.
  local BRONZE = { 2657, 3304, 2659 }
  r = poser({ [2770] = 10, [2771] = 10, [2840] = 30, [3576] = 30, [2841] = 100 }, { [2770] = 10, [2771] = 10 }, BRONZE)
  assert(lignes(r) == "2659×10", lignes(r))
  assert(r.gain == 20 * 95 - 10 * 30 - 10 * 9.5, "gain : l'étain au prix d'achat, même tiré des sacs : " .. r.gain) -- 1 505
  local p = Composants.NouveauProjet({ name = "Chaîne", lines = r.lignes })
  local res = ns.projetArbre(p)
  local cu, sn = res.caseDe.I2840, res.caseDe.I3576
  assert(cu.crafts == 10 and cu.recipeKey == 2657 and sn.crafts == 10 and sn.recipeKey == 3304, "les fontes du cuivre et de l'étain")
  assert(res.caseDe.I2770.have[1] == 10 and res.caseDe.I2771.have[1] == 10 and res.total == 0, "les minerais des sacs, rien à acheter")
  Composants.Supprimer(p.id)
  -- Répartition gourmande : le bronze (meilleur gain par minerai de cuivre) prend d'abord l'étain des sacs, le reste de
  -- l'étain se vend en barres (son meilleur bout à lui).
  local DISPUTE = { [2770] = 10, [2771] = 10, [2840] = 200, [3576] = 30, [2841] = 120 }
  r = poser(DISPUTE, { [2770] = 10, [2771] = 15 }, BRONZE)
  assert(lignes(r) == "2659×10 3304×5", lignes(r))
  -- Sacs épuisés : le bronze avec l'étain acheté rapporte encore plus que la barre de cuivre, on le propose (l'étain manque).
  r = poser(DISPUTE, { [2770] = 10, [2771] = 4 }, BRONZE)
  assert(lignes(r) == "2659×10", lignes(r))
  p = Composants.NouveauProjet({ name = "Étain acheté", lines = r.lignes })
  local manque = 0
  for _, row in ipairs((ns.orderNeeds(ns.besoinsArbre(p)))) do
    if row.id == 2771 or row.id == 3576 then manque = manque + row.need end
  end
  assert(manque > 0 and not ns.toutReuni(p), "l'étain qui manque : un Besoin")
  Composants.Supprimer(p.id)

  -- Ingrédient en plus : le Charbon de l'acier, au prix d'achat dans le gain ; Besoin du projet lancé, et déjà dans les sacs,
  -- le projet passe tout seul en Fabriquer. Un objet vendu par un marchand (charbon, sel) n'est jamais la matière d'une chaîne.
  local ACIER = { [2772] = 100, [3575] = 200, [3859] = 1000 }
  r = poser(ACIER, { [2772] = 20 }, { 3307, 3569 })
  assert(lignes(r) == "3569×20" and r.gain == 20 * 950 - 20 * 500 - 20 * 95, lignes(r) .. " " .. r.gain)
  p = Composants.NouveauProjet({ name = "Acier", lines = r.lignes, phase = "reunir" })
  assert(not ns.toutReuni(p) and not ns.avancerPhase(p), "sans charbon : en Réunir")
  local charbon
  for _, row in ipairs((ns.orderNeeds(ns.besoinsArbre(p)))) do charbon = charbon or row.id == 3857 end
  assert(charbon, "le charbon : un Besoin")
  Composants.Supprimer(p.id)
  r = poser(ACIER, { [2772] = 20, [3857] = 20 }, { 3307, 3569 })
  assert(lignes(r) == "3569×20" and r.gain == 20 * 950 - 20 * 500 - 20 * 95, "charbon des sacs : toujours au prix d'achat")
  local pa = Composants.NouveauProjet({ name = "Acier", lines = r.lignes })
  local va2 = ns.projetArbre(pa, { bags = true })
  assert(va2.rapporte == r.gain - 1, "rapporte : charbon des sacs au prix d'achat, minerai à sa vente : " .. tostring(va2.rapporte))
  Composants.Supprimer(pa.id)
  p = Composants.NouveauProjet({ name = "Acier", lines = r.lignes, phase = "reunir" })
  assert(ns.avancerPhase(p) and ns.phase(p) == "fabriquer", "le charbon dans les sacs : directement en Fabriquer")
  Composants.Supprimer(p.id)
  -- Le Sel des peaux : au prix d'achat ; seul dans les sacs, il ne propose rien (il n'achète pas de peaux).
  local CUIR = { [MOI] = { ["Travail du cuir"] = { rang = 100, connues = ens({ 3816 }) } } }
  donnees({ hv = { [783] = prix(50), [4231] = prix(200) }, recettes = RECETTES, sacs = { [783] = 10 }, marchands = MARCHANDS, metiers = CUIR })
  r = ns.calculTransformations()
  assert(lignes(r) == "3816×10" and r.gain == 10 * (190 - 50 - 47.5), lignes(r) .. " " .. r.gain)
  donnees({ hv = { [783] = prix(50), [4231] = prix(200) }, recettes = RECETTES, sacs = { [4289] = 30 }, marchands = MARCHANDS, metiers = CUIR })
  assert(#ns.calculTransformations().lignes == 0, "le sel seul : rien")
end
print("Composants : transformations rentables des sacs OK")

-- La TOC : catégorie Métiers, le socle requis (rien d'autre), ses données propres ; jamais tests/ ni check.lua.
assert(TOC:find("\n## Title: Composants\n", 1, true) and TOC:find("\n## Category: Professions\n## Category-frFR: Métiers\n", 1, true), "titre, catégorie")
assert(TOC:find("\n## Notes: Chaque objet décomposé en ses composants, jusqu'aux matières premières : l'arbre, vos projets, ce qu'il reste à réunir.\n", 1, true), "notes")
assert(TOC:find("\n## Dependencies: AzerothCommune\n## SavedVariables: ComposantsDB\n", 1, true), "dépendances : le socle seul")
assert(not TOC:find("tests/", 1, true) and not TOC:find("check", 1, true), "ni tests ni check dans la TOC")
assert(SlashCmdList.COMPOSANTS and SLASH_COMPOSANTS1 == "/composants" and SLASH_COMPOSANTS2 == "/compo", "/composants, /compo")
-- Composants ne connaît pas Handshake (ni contrat, ni autre joueur) : c'est Handshake qui se branche sur l'emplacement du bloc.
for f in TOC:gmatch("([%w_]+)%.lua") do
  local code = io.open("Composants/" .. f .. ".lua"):read("*a"):gsub("%-%-[^\n]*", "")
  assert(not code:find("Handshake", 1, true) and not code:lower():find("contrat", 1, true), f .. ".lua parle de Handshake ou de contrats")
end
-- L'index des recettes (#52) : gardé d'un calcul à l'autre, refait dès que mes recettes connues ou la base changent.
do
  local base = { [5] = { name = "Fonte du cuivre", output = 2840, reagents = { { id = 2770, qty = 1 } } } }
  donnees({ recettes = base, metiers = {} })
  local tris, tri, connues = 0, table.sort, ns.connuesDe
  table.sort = function(t, f) if t[1] and type(t[1]) == "table" and t[1].r then tris = tris + 1 end return tri(t, f) end -- (seulement les tris de recettes)
  local apprise = false
  ns.connuesDe = function() return apprise and { [5] = true } or {} end
  local function calcul() tris = 0 return (ns.craftPlan({ id = 2840, qty = 1 }, {}, {})) end
  assert(calcul().how == nil and tris > 0, "pas apprise : pas fabriquée")
  assert(calcul().how == nil and tris == 0, "rien n'a changé : l'index resservi")
  apprise = true
  assert(calcul().how == "fabriquer" and tris > 0, "recette apprise : l'index refait")
  assert(calcul().how == "fabriquer" and tris == 0)
  donnees({ recettes = { [7] = { name = "Autre", output = 2841, reagents = { { id = 2770, qty = 1 } } } }, metiers = {} })
  assert(calcul().how == nil, "autre base : l'index refait")
  table.sort, ns.connuesDe = tri, connues
end
print("Composants : index des recettes gardé OK")

-- ComposantsDB : réglages par défaut, des projets, rien de relevé.
local d = ns.db()
assert(d.options.bags and d.options.bank and not d.options.alts and not d.options.unlearned and #d.projets > 0, "réglages par défaut")
aucunReleve("à la fin")
print("Composants : TOC, données propres OK")
