-- Composants, les projets (glossaire : CONTEXT.md) : ce que je veux faire fabriquer (des objets × quantités) et mes choix
-- de case (décomposer, acheter) ; son arbre fusionné en cases (une par objet) et ses blocs (un par métier, avec qui peut
-- les faire). Il ne connaît ni contrats ni autres joueurs (l'emplacement du bloc, API.lua, les laisse à un autre add-on) ; un autre add-on peut tenir
-- ses lignes (projet tenu). Toute modification d'un projet passe par ce module, qui la signale (ns.quandChange) ; la
-- fenêtre (Fenetre.lua) ne fait que dessiner.
-- Enregistrés dans ComposantsDB.projets[i] = { id (son identité), name, lines = { { id, qty } ou { recette, fois } (une
--   fabrication, CONTEXT.md) }, choix = { [id] = "fabriquer" | "acheter" }, tenu (la raison de celui qui tient ses lignes),
--   phase ("reunir", "fabriquer" ou "fini" ; nil = Préparer, ainsi que tout projet d'avant les phases), faites = { [recette] =
--   fois déjà faites } (ns.compterFabrication), created } ;
--   ComposantsDB.courant = le rang du projet affiché ; ComposantsDB[<clé>] = un projet de passage (le Brouillon : .brouillon),
--   hors de la liste.
local _, ns = ...

local lib = AzerothCommune
local db = function() return ns.db() end
local surPassage -- la clé du projet de passage affiché (au lieu du projet de rang ComposantsDB.courant), ou nil

-- « Ce projet a changé » : fn(p, quoi) après chaque modification, quoi = "nouveau", "lignes", "choix", "nom", "tenu",
-- "phase" ou "supprime" (p : le projet qui vient de partir). Un rappel qui plante ne prive pas les autres.
local rappels = {}
function ns.quandChange(fn) rappels[#rappels + 1] = fn end
local function signaler(p, quoi)
  for _, fn in ipairs(rappels) do
    local ok, err = pcall(fn, p, quoi)
    if not ok then geterrorhandler()(err) end
  end
end

-- Un projet a une identité stable (p.id, jamais redonnée ; d.projetSeq = la dernière donnée) : supprimer ou réordonner
-- les autres ne la change pas. Son rang (d.courant pour celui affiché) ne dit que sa place dans la liste.
function ns.nouveauProjet(p)
  p = p or {}
  p.lines = p.lines or {}
  p.name = p.name or ("Projet du " .. date("%d/%m %H:%M"))
  p.created = time()
  local d = db()
  d.projetSeq = (d.projetSeq or 0) + 1
  p.id = d.projetSeq
  table.insert(d.projets, p)
  d.courant, surPassage = #d.projets, nil
  signaler(p, "nouveau")
  return p
end

-- Les projets de passage (CONTEXT.md : Brouillon, Transformations) : chacun unique et toujours là, en tête de la colonne des projets, hors
-- de leur liste (identité 0, -1… jamais donnée à un projet). On n'y commande rien, ils n'entrent dans aucuns Besoins et
-- restent en Préparer ; Lancer en fait un vrai projet et un passage vide le remplace. En afficher un ne change pas le rang
-- du projet qu'on quitte. Le Brouillon : tout Ctrl+clic droit y atterrit. Transformations : ses lignes sont recalculées
-- à chaque ouverture (Transformations.lua), une ligne retirée revient.
local PASSAGES = { { cle = "brouillon", name = "Brouillon", id = 0 }, { cle = "transformations", name = "Transformations", id = -1 } }
function ns.passage(cle)
  local d = db()
  for _, s in ipairs(PASSAGES) do
    if s.cle == cle then
      d[cle] = d[cle] or { id = s.id, name = s.name, lines = {} }
      return d[cle]
    end
  end
end
function ns.passages() -- dans l'ordre de la colonne
  local t = {}
  for i, s in ipairs(PASSAGES) do t[i] = ns.passage(s.cle) end
  return t
end
-- La clé du passage p (« brouillon »…), nil pour un vrai projet.
function ns.estPassage(p)
  if p == nil then return nil end
  for _, s in ipairs(PASSAGES) do if p == db()[s.cle] then return s.cle end end
end
function ns.ouvrirPassage(cle)
  surPassage = cle
  local p = ns.passage(cle)
  if cle == "transformations" then
    p.lines, p.choix = ns.calculTransformations().lignes, nil
    signaler(p, "lignes")
  end
  return p
end
function ns.viderPassage(p)
  p.lines, p.choix = {}, nil
  signaler(p, "lignes")
end
function ns.brouillon() return ns.passage("brouillon") end
function ns.estBrouillon(p) return ns.estPassage(p) == "brouillon" end
function ns.ouvrirBrouillon() return ns.ouvrirPassage("brouillon") end
function ns.viderBrouillon() ns.viderPassage(ns.brouillon()) end

---------------------------------------------------------------------------------------------------
-- Les phases (CONTEXT.md, Phase) : Préparer (nil) → Réunir → Fabriquer → Fini. Lancer fait passer de Préparer à Réunir ;
-- Réunir → Fabriquer et Fabriquer → Fini se font tout seuls (ns.avancerPhase), jamais de retour en arrière tout seul ; le
-- fil va à la main à n'importe quelle phase (ns.allerPhase). Tout changement de lignes ou de choix de case remet en
-- Préparer (enPreparer, sans signal à part : celui des lignes ou du choix suffit). Un projet de passage est toujours en
-- Préparer.
function ns.phase(p) return p.phase or "preparer" end
function ns.projetPhase(p, phase)
  if ns.phase(p) == phase then return end
  p.phase = phase ~= "preparer" and phase or nil
  signaler(p, "phase")
end
local function enPreparer(p) p.phase = nil end
local oublierFaites -- (plus bas, avec les fabrications faites)

-- Lancer (CONTEXT.md) : le projet passe en Réunir et le renvoie. Sur un projet de passage : un vrai projet en Réunir, avec
-- ses lignes et ses choix de case, et un passage vide le remplace ; nil s'il est vide. Le Brouillon le nomme d'après sa
-- première ligne, Transformations « Transformations 26/11 ». Le fournisseur de l'emplacement peut le refuser (ns.refusLancer) : nil et sa raison, le projet reste en
-- Préparer.
function ns.lancer(p)
  local refus = ns.refusLancer(p)
  if refus then return nil, refus end
  local cle = ns.estPassage(p)
  if not cle then ns.projetPhase(p, "reunir") return p end
  if #p.lines == 0 then return nil, p.name .. " : rien à lancer" end
  local nom
  if cle == "brouillon" then
    local l = p.lines[1]
    -- le nom (relevé, catalogue) d'abord : le lien d'un objet pas en cache dit « Unknown »
    nom = l.id and (ns.nomObjet(l.id) or ns.itemLabel(l.id)) or (ns.recipes()[l.recette] or {}).name
    nom = nom and (nom:match("%[(.-)%]") or nom)
  else
    nom = p.name .. " " .. date("%d/%m")
  end
  local q = ns.nouveauProjet({ name = nom, lines = p.lines, choix = p.choix, phase = "reunir" })
  ns.viderPassage(p)
  return q
end

-- Le fil : le projet à cette phase, et le projet. Quitter Préparer, c'est lancer d'abord (un passage devient un projet) :
-- refusé (passage vide, ou le fournisseur de l'emplacement), nil et la raison, rien ne bouge.
function ns.allerPhase(p, phase)
  if phase ~= "preparer" and ns.phase(p) == "preparer" then
    local q, raison = ns.lancer(p)
    if not q then return nil, raison end
    p = q
  end
  ns.projetPhase(p, phase)
  return p
end

-- Ce qui se fait tout seul, la seule règle des phases (les deux vues l'appellent avant de se dessiner) : Réunir → Fabriquer
-- quand tout est réuni (ns.reuni, Besoins.lua ; besoins = l'arbre des Besoins s'il est déjà calculé), Fabriquer → Fini
-- quand il n'y a plus rien à fabriquer (ns.projetFini, Fabriquer.lua ; res = l'arbre du projet s'il est déjà calculé) ;
-- les deux attendent aussi ce que le fournisseur de l'emplacement a pris en charge (ns.closEmplacement). Si le fournisseur
-- dit Fini lui-même (ns.finiEmplacement : vrai ou faux), lui seul décide de Fini, sans l'arbre : vrai, un projet lancé
-- (Réunir ou Fabriquer) passe en Fini. Le fournisseur n'est interrogé qu'une fois par appel (fini, puis clos). Rend true si
-- la phase a changé.
function ns.avancerPhase(p, res, besoins)
  local avant = ns.phase(p)
  if ns.estPassage(p) or (avant ~= "reunir" and avant ~= "fabriquer") then return false end
  local fini = ns.finiEmplacement(p)
  if fini then ns.projetPhase(p, "fini") return true end
  if not ns.closEmplacement(p) then return false end
  if avant == "reunir" and ns.reuni(p, besoins or ns.besoinsArbre(p)) then ns.projetPhase(p, "fabriquer") end
  if fini == nil and ns.phase(p) == "fabriquer" and ns.projetFini(res or ns.projetArbre(p, nil, ns.apportsEmplacement(p))) then
    ns.projetPhase(p, "fini")
  end
  return ns.phase(p) ~= avant
end

---------------------------------------------------------------------------------------------------
-- L'emplacement du bloc (API.lua, Composants.Emplacements) : le fournisseur qu'un autre add-on pose, et la part confiée.
-- Le fournisseur de p, s'il en a un : jamais pour un projet de passage (on n'y commande rien), qui ne lui est donc jamais
-- passé.
function ns.fournisseurDe(p) return not ns.estPassage(p) and ns.fournisseur or nil end
-- Appeler le fournisseur : une erreur chez lui ne casse rien (elle est signalée).
local function appel(fn, ...)
  local ok, r = pcall(fn, ...)
  if ok then return r end
  geterrorhandler()(r)
end
-- Demander au fournisseur (s'il est là pour p et a ce champ) : f[quoi](...) ; nil sans lui.
function ns.demander(p, quoi, ...)
  local f = ns.fournisseurDe(p)
  if f and f[quoi] then return appel(f[quoi], ...) end
end
-- Le bloc (nil = le projet entier) est-il confié ?
local function confie(p, bloc) return ns.demander(p, "confie", p, bloc) and true or false end
-- Les blocs confiés de p, sur son arbre res : entier = le projet entier l'est ; confies = { [métier] = true }. Le
-- fournisseur reçoit le bloc des faits nommés (ns.faitsArbre), jamais celui de l'intérieur.
function ns.confies(p, res)
  local entier, confies = #res.roots > 0 and confie(p, nil), {}
  for _, b in ipairs(ns.faitsArbre(res).blocs) do confies[b.key] = confie(p, b) or nil end
  return entier, confies
end
-- La part des blocs confiés (confies = { [métier] = true }) dans l'arbre res, une quantité par case : { [case] = n } —
-- leurs cases en entier, et pour une case hors bloc la part des liens qui viennent d'une case sortie en entier (une case
-- qui sort en entier transmet toute sa demande à ses enfants) ; une matière partagée avec mes propres cases n'y compte
-- que pour la part de l'artisan (CONTEXT.md, Besoins). Sans ce que le joueur leur donne (ns.partConfiee) ; le dessin
-- s'en sert faute de mieux (ns.reduire, Fenetre.lua).
function ns.partDesBlocs(res, confies)
  local part, enBloc, liensVers = {}, {}, {}
  if not (confies and next(confies)) then return part end
  for _, grp in ipairs(res.blocs) do
    for _, n in ipairs(grp.cases) do enBloc[n], part[n] = true, confies[grp.key] and n.qty or nil end
  end
  for _, e in ipairs(res.liens) do
    liensVers[e.to] = liensVers[e.to] or {}
    table.insert(liensVers[e.to], e)
  end
  local function sortie(n)
    if part[n] == nil and not enBloc[n] then
      part[n] = 0 -- (contre une boucle)
      local q = 0
      for _, e in ipairs(liensVers[n] or {}) do if sortie(e.from) >= e.from.qty then q = q + e.qty end end
      part[n] = math.min(n.qty, q)
    end
    return part[n] or 0
  end
  for _, n in ipairs(res.cases) do sortie(n) end
  for n, q in pairs(part) do if q <= 0 then part[n] = nil end end
  return part
end
-- La part confiée (CONTEXT.md, Besoins) : ce que le joueur n'a pas à réunir, { [case] = n } — tout l'arbre quand le
-- projet entier est confié, sinon la part des blocs confiés (ns.partDesBlocs) ; sauf ce que le joueur leur donne
-- lui-même (aDonner), et ce qu'il lui faut pour le faire lui-même (sa case entière), qui restent à réunir en entier.
-- Rend aussi entier et confies (ns.confies).
function ns.partConfiee(p, res)
  local entier, confies = ns.confies(p, res)
  local part = {}
  if entier then for _, n in ipairs(res.cases) do part[n] = n.qty end
  else part = ns.partDesBlocs(res, confies) end
  local donne = ns.demander(p, "aDonner", p) or {}
  local function rendre(n)
    if not part[n] then return end
    part[n] = nil
    for _, k in ipairs(n.children or {}) do rendre(k) end
  end
  for n in pairs(part) do if donne[n.id] then rendre(n) end end
  return part, entier, confies
end
-- Ma part d'une case dont q sort avec la part confiée : la case telle quelle sans part, nil quand elle sort en entier,
-- sinon une copie qui ne demande plus que qty − q : le stock pris d'abord (sacs, courrier, banque, autres persos), le reste
-- à acheter, son coût au prorata. Les Besoins, la Lettre et la case dessinée la lisent.
-- ponytail: coût au prorata de l'achat entier, pas palier par palier (AzerothCommune.PrixAchat) ; écart minime.
function ns.maPart(n, q)
  if not q or q <= 0 then return n end
  if q >= n.qty then return nil end
  local m = setmetatable({ qty = n.qty - q, have = {} }, { __index = n })
  local reste = m.qty - n.made - (n.apport or 0)
  for i = 1, 4 do m.have[i] = math.max(0, math.min(n.have[i], reste)); reste = reste - m.have[i] end
  m.need = math.max(0, reste)
  m.cost = (n.need or 0) > 0 and math.floor((n.cost or 0) * m.need / n.need + 0.5) or 0
  return m
end
-- Tout ce que le fournisseur a pris en charge pour p est-il arrivé ? Vrai sans lui (ou sans ce champ) ; une erreur chez
-- lui (signalée) : non.
function ns.closEmplacement(p)
  local f = ns.fournisseurDe(p)
  if not (f and f.clos) then return true end
  return appel(f.clos, p) and true or false
end
-- Le fournisseur refuse-t-il Lancer ? Sa raison (« Lancer (<raison>) »), ou nil. Une erreur chez lui (signalée) : nil.
function ns.refusLancer(p)
  local r = ns.demander(p, "lancer", p)
  return type(r) == "string" and r or nil
end
-- Le fournisseur dit-il Fini lui-même ? true ou false (lui seul décide), nil (la règle de Composants : l'arbre plein et
-- clos ; aussi sans lui, sans ce champ, ou sur une erreur chez lui, signalée).
function ns.finiEmplacement(p)
  local r = ns.demander(p, "fini", p)
  if r == nil then return nil end
  return r and true or false
end
-- Les cases que le fournisseur dit fournies par un autre (nil sans lui) : elles sortent de l'arbre.
function ns.apportsEmplacement(p) return ns.demander(p, "apports", p) end

function ns.projetCourant()
  if surPassage then return ns.passage(surPassage) end
  local d = db()
  if #d.projets == 0 then ns.nouveauProjet() end
  d.courant = math.min(math.max(1, d.courant or 1), #d.projets)
  return d.projets[d.courant]
end

-- Supprime le projet affiché et le renvoie.
function ns.supprimerProjet()
  local p = table.remove(db().projets, db().courant)
  if p then signaler(p, "supprime") end
  return p
end

-- Le projet d'identité id, et son rang ; nil s'il n'existe plus.
function ns.projet(id)
  for i, p in ipairs(db().projets) do
    if p.id == id then return p, i end
  end
end

-- Le projet d'identité id, affiché ; nil s'il n'existe plus.
function ns.ouvrirProjet(id)
  local p, i = ns.projet(id)
  if p then db().courant, surPassage = i, nil end
  return p
end

---------------------------------------------------------------------------------------------------
-- Projet tenu (CONTEXT.md) : un autre add-on prend les lignes du projet (lignes : les nouvelles, sinon
-- celles qu'il a) en donnant une raison ; ajouter, retirer une ligne ou changer une quantité sont alors refusés avec
-- cette raison telle quelle, les choix de case restent libres. Le projet ne sait pas pourquoi il est tenu ; raison nil :
-- il est rendu. De nouvelles lignes (une tranche recalculée) le remettent en Préparer ; le rendre ne change pas sa phase.
-- Des lignes invalides (fabrication sans nombre de fois, recette absente de la base, objet sans quantité) sont refusées en
-- entier : renvoie true, ou false, raison (le projet n'est alors pas touché).
function ns.projetTenir(p, raison, lignes)
  for i, l in ipairs(lignes or {}) do
    if l.recette then
      if not ns.recipes()[l.recette] then return false, ("ligne %d : recette %s absente de la base"):format(i, tostring(l.recette)) end
      if type(l.fois) ~= "number" or l.fois < 1 then return false, ("ligne %d : nombre de fois manquant"):format(i) end
    elseif not (l.id and type(l.qty) == "number" and l.qty >= 1) then
      return false, ("ligne %d : ni recette ni objet avec quantité"):format(i)
    end
  end
  p.tenu = raison
  if lignes then p.lines, p.faites = lignes, nil; enPreparer(p) end
  signaler(p, "tenu")
  return true
end

-- Les fabrications déjà faites d'un projet lancé (p.faites[recette]) : une ligne fabrication n'en demande plus que
-- fois − faites (ns.projetArbre), partout où l'arbre se calcule (arbre, Besoins, coût, prochaine fabrication, Fini). Chaque
-- incantation réussie d'une recette (UNIT_SPELLCAST_SUCCEEDED du joueur, son sort = la clé de la recette, Fabriquer.lua), par
-- le bouton d'action ou par « Créer » / « Créer tout » du jeu, compte pour UN projet : le projet affiché s'il est lancé
-- (Réunir ou Fabriquer) et qu'il lui reste cette fabrication à faire, sinon le premier de la liste dans ce cas ; aucun :
-- rien. Oubliées quand ses lignes changent (Tenir avec des lignes, Quantite, Retirer de cette ligne), pas en revenant à
-- Préparer par le fil. Rend le projet compté, ou nil.
-- ponytail: une recette sur une seule ligne par projet (Maîtrise additionne les étapes d'une même recette).
local function resteAFaire(p, recette)
  local ph = ns.phase(p)
  if ph ~= "reunir" and ph ~= "fabriquer" then return false end
  for _, l in ipairs(p.lines) do
    if l.recette == recette then return (p.faites and p.faites[recette] or 0) < l.fois end
  end
  return false
end
function ns.compterFabrication(recette)
  if not recette then return nil end
  local p = not surPassage and #db().projets > 0 and ns.projetCourant() or nil
  if not (p and resteAFaire(p, recette)) then
    p = nil
    for _, q in ipairs(db().projets) do if resteAFaire(q, recette) then p = q break end end
  end
  if not p then return nil end
  p.faites = p.faites or {}
  p.faites[recette] = (p.faites[recette] or 0) + 1
  return p
end
oublierFaites = function(p, recette)
  if recette and p.faites then
    p.faites[recette] = nil
    if not next(p.faites) then p.faites = nil end
  end
end

-- « Peut-on modifier quoi sur ce projet ? » (la fenêtre grise d'après elle) : true, ou false, raison.
function ns.projetPeut(p, quoi)
  if quoi == "lignes" and p.tenu then return false, p.tenu end
  return true
end

-- Chaque modification des lignes renvoie true, ou false, raison.
function ns.projetAjouter(p, id, qty)
  local ok, raison = ns.projetPeut(p, "lignes")
  if not ok then return false, raison end
  for _, l in ipairs(p.lines) do
    if l.id == id then l.qty = qty; enPreparer(p); signaler(p, "lignes") return true end
  end
  p.lines[#p.lines + 1] = { id = id, qty = qty }
  enPreparer(p)
  signaler(p, "lignes")
  return true
end

function ns.projetQuantite(p, i, qty)
  local ok, raison = ns.projetPeut(p, "lignes")
  if not ok then return false, raison end
  if not p.lines[i] then return false, "cette ligne n'existe pas" end
  if qty and qty >= 1 then p.lines[i][p.lines[i].recette and "fois" or "qty"] = math.min(qty, 9999) end -- fabrication : fois
  oublierFaites(p, p.lines[i].recette)
  enPreparer(p)
  signaler(p, "lignes")
  return true
end

function ns.projetRetirer(p, i)
  local ok, raison = ns.projetPeut(p, "lignes")
  if not ok then return false, raison end
  oublierFaites(p, p.lines[i] and p.lines[i].recette)
  table.remove(p.lines, i)
  enPreparer(p)
  signaler(p, "lignes")
  return true
end

-- choix = "fabriquer" (« + », décomposer), "acheter" (« – », tout fait) ou nil (le calcul des prix décide) ; libre
-- même dans un projet tenu. La case racine d'une fabrication l'ignore (toujours fabriquée) : le choix ne vaut que pour
-- les autres apparitions de l'objet, composant d'une autre ligne (Composants#9).
function ns.projetChoix(p, id, choix)
  p.choix = p.choix or {}
  p.choix[id] = choix
  if not next(p.choix) then p.choix = nil end
  enPreparer(p)
  signaler(p, "choix")
  return true
end

function ns.projetRenommer(p, name)
  p.name = name
  signaler(p, "nom")
end

---------------------------------------------------------------------------------------------------
-- Les cases : roots[i] = plan d'une ligne (ns.plan), fusionnés. Clés : "T<i>" la ligne i, "I<id>" un objet (toutes ses
-- apparitions additionnées). Un objet peut être en partie en stock, en partie fabriqué (made), en partie acheté (need),
-- ou retiré de l'arbre (apport : une case fournie par un autre, l'emplacement du bloc). n.choix = le choix de case du projet ; n.parents / n.children et les liens (from, to, qty) : l'arbre.
local function cases(roots, choix)
  local nodes, list, edges, byPair = {}, {}, {}, {}
  local function nodeOf(key, kind, id)
    local n = nodes[key]
    if not n then
      n = { key = key, kind = kind, id = id, qty = 0, have = { 0, 0, 0, 0 }, need = 0, cost = 0, made = 0, madeCost = 0, crafts = 0, apport = 0,
        parents = {}, children = {}, choix = choix[id] }
      nodes[key], list[#list + 1] = n, n
    end
    return n
  end
  local function edge(from, to, qty)
    local k = from.key .. ">" .. to.key
    local e = byPair[k]
    if not e then
      e = { from = from, to = to, qty = 0 }
      byPair[k], edges[#edges + 1] = e, e
      to.parents[#to.parents + 1], from.children[#from.children + 1] = from, to
    end
    e.qty = e.qty + qty
  end
  local function add(n, p)
    n.qty = n.qty + p.qty
    for i = 1, 4 do n.have[i] = n.have[i] + p.have[i] end
    n.craftable = n.craftable or p.craftable
    if p.how == "apport" then
      n.apport = n.apport + p.qty
    elseif p.how == "fabriquer" then
      n.made, n.madeCost, n.crafts = n.made + p.need, n.madeCost + p.cost, n.crafts + p.crafts
      n.recipe, n.unknown, n.incomplete = p.recipe, n.unknown or not p.known, n.incomplete or p.incomplete
      n.recipeKey = n.recipeKey or p.recipeKey
      if p.buy then n.buy = (n.buy or 0) + p.buy end
      for _, part in ipairs(p.parts) do
        local c = nodeOf("I" .. part.id, "item", part.id)
        add(c, part)
        edge(n, c, part.qty)
      end
    else
      n.need, n.cost = n.need + p.need, n.cost + (p.cost or 0)
      if p.need > 0 and not p.cost then n.unpriced = true end
      if p.how ~= "stock" then n.how = p.how end
      n.partial = n.partial or p.partial
    end
  end
  for i, r in ipairs(roots) do
    if r.id then
      local t = nodeOf("T" .. i, "target", r.id)
      t.index, t.fabrication, t.faites = i, r.fabrication, r.faites -- faites : les objets déjà fabriqués de cette ligne
      if r.fabrication then t.choix = nil end -- toujours fabriquée : le choix de l'objet vaut pour ses autres cases
      add(t, r)
    else -- une fabrication sans objet produit (un enchantement) : seulement ses composants, sans case au-dessus
      for _, part in ipairs(r.parts) do add(nodeOf("I" .. part.id, "item", part.id), part) end
    end
  end
  return { cases = list, caseDe = nodes, liens = edges }
end

-- Qui fabrique quoi. La liste des artisans est pour l'instant tes persos ; plus tard une guilde ou des amis
-- (synchronisés quand ils sont connectés), sous la même forme : { key, name, ranks = { [métier] = niveau },
-- known = { [recette] = true } }. Ton perso connecté passe en premier, puis par nom (l'ordre de Personnages du socle) ; un
-- perso sans métier relevé n'y est pas.
-- Composants#54 remplacera cette liste par les questions du socle là où elle sert.
function ns.crafters()
  local list = {}
  for _, p in ipairs(lib.Personnages()) do
    local metiers = lib.Metiers(p.guid)
    if metiers then
      local e = { key = p.guid, name = p.nom or "?", ranks = {}, known = {} } -- key : le GUID ; name : « Prénom Nom »
      for prof, m in pairs(metiers) do
        e.ranks[prof] = m.rang or 0
        for k in pairs(m.connues or {}) do e.known[k] = true end
      end
      list[#list + 1] = e
    end
  end
  return list
end

-- Le métier d'une case fabriquée (la clé de son bloc), nil sinon.
local function metier(n) return n.made > 0 and n.recipe and (n.recipe.profession or "Métier inconnu") or nil end

-- Les blocs : les cases fabriquées d'un même métier, et qui, dans la liste des artisans, a ce métier (son niveau, combien
-- de ces recettes il connaît). res.blocs = { { key (le métier), level (niveau requis le plus haut), recipes = { { key,
-- name, level, known = { noms } } }, crafters = { { name, rank, known } }, best (celui qui en connaît le plus), cases,
-- deliver / qty (ce qu'il livre), inputs (ce qu'il reçoit des autres blocs), step } }, de la dernière étape à la
-- première ; res.blocDe[métier]. Chaque case fabriquée garde n.who (qui connaît sa recette, sinon qui a le métier,
-- sinon false) et n.whoKnows.
-- res.livraisons : tout ce que le bloc B fabrique pour une case du bloc A = UNE livraison B -> A (une par sens) :
-- { maker, client (métiers, ou "reste"), player (qui fait B), lines = { id… }, qty = { [id] }, edges } ; e.livraison.
-- ponytail: qui fait quoi reste automatique ; le choix à la main viendra avec les listes d'amis.
local function blocs(res, crafters)
  local groups, byKey = {}, {}
  for _, n in ipairs(res.cases) do
    local prof = metier(n)
    if prof then
      local grp = byKey[prof]
      if not grp then
        grp = { key = prof, level = 0, recipes = {}, seen = {}, cases = {} }
        byKey[prof], groups[#groups + 1] = grp, grp
      end
      grp.cases[#grp.cases + 1] = n
      local found, knows
      for _, c in ipairs(crafters) do
        if n.recipeKey and c.known[n.recipeKey] then found, knows = c, true break end
        if not found and c.ranks[prof] then found = c end
      end
      n.who, n.whoKnows = found and found.name or false, knows or false
      local rk = n.recipeKey or n.id
      if not grp.seen[rk] then
        local r = { key = n.recipeKey, name = n.recipe.name or ns.itemLabel(n.id), level = n.recipe.level, known = {} }
        for _, c in ipairs(crafters) do if n.recipeKey and c.known[n.recipeKey] then r.known[#r.known + 1] = c.name end end
        grp.seen[rk], grp.recipes[#grp.recipes + 1] = true, r
        grp.level = math.max(grp.level, r.level or 0)
      end
    end
  end
  for _, grp in ipairs(groups) do
    grp.crafters = {}
    for _, c in ipairs(crafters) do
      if c.ranks[grp.key] then
        local k = 0
        for _, r in ipairs(grp.recipes) do if r.key and c.known[r.key] then k = k + 1 end end
        grp.crafters[#grp.crafters + 1] = { name = c.name, rank = c.ranks[grp.key], known = k }
      end
    end
    table.sort(grp.crafters, function(a, b) if a.known ~= b.known then return a.known > b.known end return a.rank > b.rank end)
    grp.best = grp.crafters[1] and grp.crafters[1].name or nil
  end
  local orders, byPair = {}, {}
  for _, e in ipairs(res.liens) do
    local maker, client = metier(e.to), metier(e.from) or "reste"
    if maker and maker ~= client then
      local k = maker .. ">" .. client
      local o = byPair[k]
      if not o then
        o = { maker = maker, client = client, player = byKey[maker].best, lines = {}, qty = {}, edges = {} }
        byPair[k], orders[#orders + 1] = o, o
      end
      if not o.qty[e.to.id] then o.lines[#o.lines + 1] = e.to.id end
      o.qty[e.to.id] = (o.qty[e.to.id] or 0) + e.qty
      o.edges[#o.edges + 1], e.livraison = e, o
    end
  end
  -- Un bloc : ce qu'il livre (aux autres blocs, et les objets du projet qu'il fabrique), ce qu'il reçoit des autres
  -- blocs (ses apports quand on le confie à un autre). Étape = 1 + la plus haute étape de ses fournisseurs : on fait du
  -- bas vers le haut.
  for _, grp in ipairs(groups) do grp.deliver, grp.qty, grp.inputs = {}, {}, {} end
  local function give(grp, id, q)
    if not grp.qty[id] then grp.deliver[#grp.deliver + 1] = id end
    grp.qty[id] = (grp.qty[id] or 0) + q
  end
  for _, n in ipairs(res.cases) do
    if n.kind == "target" and metier(n) then give(byKey[metier(n)], n.id, n.qty) end
  end
  for _, o in ipairs(orders) do
    for _, id in ipairs(o.lines) do
      give(byKey[o.maker], id, o.qty[id])
      if byKey[o.client] then byKey[o.client].inputs[id] = true end
    end
  end
  local busy = {}
  local function step(grp)
    if grp.step then return grp.step end
    if busy[grp] then return 1 end -- boucle entre métiers : coupée
    busy[grp] = true
    local st = 1
    for _, o in ipairs(orders) do
      if o.client == grp.key and byKey[o.maker] then st = math.max(st, step(byKey[o.maker]) + 1) end
    end
    busy[grp], grp.step = nil, st
    return st
  end
  for _, grp in ipairs(groups) do step(grp) end
  -- La dernière étape d'abord (les objets du projet), puis en descendant ; à étape égale, les métiers que quelqu'un a
  -- d'abord, puis par nom.
  table.sort(groups, function(a, b)
    if a.step ~= b.step then return a.step > b.step end
    if (#a.crafters > 0) ~= (#b.crafters > 0) then return #a.crafters > 0 end
    return a.key < b.key
  end)
  res.blocs, res.blocDe, res.livraisons = groups, byKey, orders
  -- Le temps de fabrication (AzerothCommune#70, comme Maîtrise) : fabrications restantes × temps d'incantation de la recette
  -- (cast, secondes, de la base des recettes), par bloc (grp.temps) et en tout (res.temps, avec les enchantements, qui n'ont
  -- pas de case) ; tempsIncomplet = une recette sans cast connu (son temps n'est pas compté).
  local function ajouter(t, crafts, recette)
    if crafts <= 0 then return end
    if recette and recette.cast then t.temps = t.temps + crafts * recette.cast else t.tempsIncomplet = true end
  end
  res.temps = 0
  for _, grp in ipairs(groups) do
    grp.temps = 0
    for _, n in ipairs(grp.cases) do ajouter(grp, n.crafts, n.recipe) end
    res.temps, res.tempsIncomplet = res.temps + grp.temps, res.tempsIncomplet or grp.tempsIncomplet
  end
  for _, r in ipairs(res.roots or {}) do
    if r.fabrication and not r.id then ajouter(res, r.crafts, r.recipe) end
  end
end

-- Valeur à l'HV (CONTEXT.md) des objets que fabriquent ces lignes : chacun au prix le plus bas de l'HV × sa quantité ; nil
-- dès qu'un objet n'a pas de prix (ou qu'une fabrication ne produit pas d'objet). Avec le coût complet, ce que ça rapporte :
-- la valeur moins la part de l'HV (5 %) et le dépôt d'une annonce de 8 h (AzerothCommune.Depot : taux mesuré par le socle,
-- 20 % de la revente au marchand sinon, au moins le minimum par objet), compté comme perdu, comme le Négoce ; moins le coût,
-- et moins ce que vaut ce que le projet prend dans le stock (valeurStock) : rien n'est gratuit, le minerai des sacs se serait
-- vendu.
-- ponytail: au prix le plus bas, pas 1 pc dessous ni l'écoulement ; le Négoce le fait pour ses lots.
local PART_HV = 0.05
local DUREE = 8 -- la durée d'une annonce, en heures (celle d'aujourd'hui)
local function valeurHV(roots, total, incomplete, stock)
  if #roots == 0 then return nil end
  local valeur, depot = 0, 0
  for _, r in ipairs(roots) do
    if r.qty > 0 then -- une fabrication toute faite ne compte plus
      local l = r.id and lib.Cours(r.id)
      if not (l and l.min) then return nil end
      valeur = valeur + l.min * r.qty
      depot = depot + lib.Depot(r.id, r.qty, DUREE)
    end
  end
  if valeur == 0 then return nil end
  return valeur, not incomplete and stock and math.floor(valeur * (1 - PART_HV)) - depot - total - stock or nil
end
-- Le dépôt par objet, sans le minimum d'une annonce.
-- ponytail: le socle ne rend que le dépôt d'une annonce (AzerothCommune.Depot, minimum compris) : celui d'un million
-- d'objets, divisé (à 1e-6 pc près) ; sans revente au marchand, aucun dépôt (Depot n'y rendrait que son minimum). Une
-- question du dépôt par objet au socle si un autre add-on en a besoin.
local function depotParObjet(id)
  local o = lib.Objet(id)
  if not (o and (o.prixRevente or 0) > 0) then return 0 end
  return lib.Depot(id, 1e6, DUREE) / 1e6
end
-- Ce que rapporte la vente d'un objet id à l'HV, par objet, au même compte : son prix le plus bas, moins la part de l'HV et
-- le dépôt de 8 h (sans le minimum) ; nil sans prix. Pour les Transformations (Transformations.lua).
function ns.venteHV(id)
  local l = lib.Cours(id)
  if not (l and l.min) then return nil end
  return l.min * (1 - PART_HV) - depotParObjet(id)
end

-- Ce que vaut ce que l'arbre prend dans le stock (sacs, courrier, banque, autres persos) : ce qu'on en tirerait en le vendant à l'HV
-- (ns.venteHV), à défaut son prix d'achat (le charbon, chez le marchand) ; nil si un objet pris n'a ni l'un ni l'autre.
local function valeurStock(roots)
  local total = 0
  local function visite(n)
    local h = n.have
    local pris = h and (h[1] + h[2] + h[3] + h[4]) or 0
    if pris > 0 and total then
      local v = ns.venteHV(n.id)
      v = v and v * pris or lib.PrixAchat(n.id, pris)
      total = v and total + v or nil
    end
    for _, c in ipairs(n.parts or {}) do visite(c) end
  end
  for _, r in ipairs(roots) do visite(r) end
  return total and math.floor(total)
end

-- L'arbre d'un projet, comme s'il était seul (tout le stock pour lui, ses lignes l'une après l'autre sur ce stock). p : un
-- projet, ou toute table { lines, choix } (un autre add-on y passe une part du projet). opts : options de stock et de recettes
-- (celles de la fenêtre par défaut). apports (facultatif) = { [id] = true }, les cases fournies par un autre :
-- elles sortent de l'arbre, le projet ne les garde pas.
-- Renvoie { roots, cases, caseDe, liens, blocs, blocDe, livraisons, total, incomplete, valeur, rapporte }.
function ns.projetArbre(p, opts, apports)
  local roots, stock, total, incomplete = {}, nil, 0, false
  for i, l in ipairs(p.lines) do
    local faites = l.recette and p.faites and p.faites[l.recette]
    if faites then l = { recette = l.recette, fois = math.max(0, l.fois - faites) } end -- ce qu'il reste à faire
    roots[i], stock = ns.craftPlan(l, opts or db().options, stock, apports, p.choix)
    if faites and faites > 0 then roots[i].faites = faites * math.max(1, roots[i].recipe.made_min or 1) end -- en objets
    total = total + (roots[i].cost or 0)
    incomplete = incomplete or roots[i].incomplete or not roots[i].cost
  end
  local res = cases(roots, p.choix or {})
  res.roots, res.total, res.incomplete = roots, total, incomplete
  res.valeur, res.rapporte = valeurHV(roots, total, incomplete, valeurStock(roots))
  blocs(res, ns.crafters())
  return res
end

-- Les faits nommés de l'arbre res (API.lua, Composants.Arbre) : une table neuve, rien de l'intérieur (ni cases, ni plan).
-- Un bloc : key, best, artisans, livre = { { id, qty } }, entre = { { id, qty, autreBloc } } (ce qui entre dans ses
-- cases sans en être : la somme des liens de ses cases vers cette case, autreBloc = livré par un autre bloc). entrees :
-- toutes les cases sauf les lignes (ce qu'on peut apporter au projet entier) ; apports : les cases fournies, triées par
-- identifiant ; lignes[i] = { cout, apports = { [id] = qté } }, le coût de la ligne i et ses apports.
-- Gardés par arbre (une table faible) : l'emplacement du bloc les passe au fournisseur à chaque dessin.
local faitsDe = setmetatable({}, { __mode = "k" })
function ns.faitsArbre(res)
  if faitsDe[res] then return faitsDe[res] end
  local f = { blocs = {}, blocDe = {}, entrees = {}, apports = {}, lignes = {}, total = res.total, incomplete = res.incomplete }
  local lien, enBloc = {}, {}
  for _, e in ipairs(res.liens) do lien[e.from.key .. ">" .. e.to.key] = e.qty end
  for _, grp in ipairs(res.blocs) do for _, n in ipairs(grp.cases) do enBloc[n] = grp end end
  for _, grp in ipairs(res.blocs) do
    local b, vu = { key = grp.key, best = grp.best, artisans = {}, livre = {}, entre = {} }, {}
    for i, c in ipairs(grp.crafters) do b.artisans[i] = { name = c.name, rank = c.rank, known = c.known } end
    for i, id in ipairs(grp.deliver) do b.livre[i] = { id = id, qty = grp.qty[id] } end
    for _, n in ipairs(grp.cases) do
      for _, k in ipairs(n.children) do
        if enBloc[k] ~= grp then
          local x = vu[k.id]
          if not x then
            x = { id = k.id, qty = 0, autreBloc = grp.inputs[k.id] or false }
            vu[k.id], b.entre[#b.entre + 1] = x, x
          end
          x.qty = x.qty + lien[n.key .. ">" .. k.key]
        end
      end
    end
    f.blocs[#f.blocs + 1], f.blocDe[grp.key] = b, b
  end
  for _, n in ipairs(res.cases) do
    if n.kind ~= "target" then f.entrees[#f.entrees + 1] = { id = n.id, qty = n.qty } end
    if n.apport > 0 then f.apports[#f.apports + 1] = { id = n.id, qty = n.apport } end
  end
  table.sort(f.apports, function(a, b) return a.id < b.id end)
  for i, r in ipairs(res.roots) do
    local l = { cout = r.cost or 0, apports = {} }
    local function visite(n)
      if n.how == "apport" then l.apports[n.id] = (l.apports[n.id] or 0) + n.qty return end
      for _, c in ipairs(n.parts or {}) do visite(c) end
    end
    visite(r)
    f.lignes[i] = l
  end
  faitsDe[res] = f
  return f
end

---------------------------------------------------------------------------------------------------
-- /composants demo [set|ceinture|hasard] : un projet d'essai parlant. Choisis dans les données (arbres profonds qui
-- traversent plusieurs métiers, tools/crafts_critiques.py de l'atelier) :
--   set      : l'ensemble en thorium enchanté (heaume, cuirasse, jambières) — forge 300 + alchimie, enchantement, minage ;
--   ceinture : ceinture de prévention gnome (ingénierie 215, 5 métiers) + ceinture barbare (cuir 200, 4 métiers) ;
--   hasard   : 2 objets par métier tirés au hasard (pour charger la fenêtre).
local DEMOS = {
  set = { name = "Essai : set en thorium enchanté", ids = { 12620, 12618, 12619 } },
  ceinture = { name = "Essai : ceintures multi-métiers", ids = { 10721, 4264 } },
}
function ns.demoProjet(kind, perProf)
  local d = DEMOS[kind or "set"]
  if d then
    local lines = {}
    for _, id in ipairs(d.ids) do lines[#lines + 1] = { id = id, qty = 1 } end
    return ns.nouveauProjet({ name = d.name, lines = lines })
  end
  local recipes, makes, byProf = ns.recipes(), {}, {}
  for _, r in pairs(recipes) do if r.output then makes[r.output] = true end end
  for _, r in pairs(recipes) do
    if r.output and r.profession and r.reagents then
      for _, g in ipairs(r.reagents) do
        if makes[g.id] then
          byProf[r.profession] = byProf[r.profession] or {}
          table.insert(byProf[r.profession], r.output)
          break
        end
      end
    end
  end
  local lines, seen = {}, {}
  for _, list in pairs(byProf) do
    for _ = 1, math.min(perProf or 2, #list) do
      local id = table.remove(list, math.random(#list))
      if not seen[id] then seen[id], lines[#lines + 1] = true, { id = id, qty = 1 } end
    end
  end
  return ns.nouveauProjet({ name = "Essai : au hasard", lines = lines })
end
