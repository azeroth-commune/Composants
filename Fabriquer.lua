-- Composants, la prochaine fabrication du projet affiché (CONTEXT.md) : en phase Fabriquer, le seul bouton d'action de la
-- grande vue, en bas, la nomme (« Silex à aiguiser ×7 ») et sa case est cerclée d'ambre dans l'arbre. Clic = une
-- fabrication, clic droit = tout ce que les sacs permettent (le jeu enchaîne lui-même, comme son « Créer tout ») ; sans la
-- fenêtre du bon métier, « Ouvre Forge » (un bouton sécurisé dont la macro lance le métier). Le compte avance comme dans
-- l'arbre : l'objet fabriqué arrive dans les sacs et l'arbre le déduit. C'est le seul endroit où l'on fabrique (plus de
-- bouton sous la fenêtre de métier). Jamais deux recettes sur un clic. Un métier que le personnage n'a pas : le bouton
-- prépare la Lettre du projet pour celui de mes personnages qui l'a (Lettre.lua).
-- Forever, API moderne : C_TradeSkillUI.CraftRecipe(recette, nombre), l'appel même du bouton « Créer » du jeu
-- (Blizzard_ProfessionsTemplates/Blizzard_ProfessionsTransaction.lua:354) ; GetCraftableCount (combien les sacs en
-- permettent), GetRecipeInfo(...).learned, GetRecipeRequirements (outils, forge) ; le métier ouvert :
-- GetBaseProfessionInfo().professionName, comme le relevé du socle (AzerothCommune.lua:264).
local _, ns = ...
local lib = AzerothCommune

-- Le nom d'un objet sur un bouton : le lien du jeu (sa couleur), sans les crochets.
local function nom(id) return (ns.itemLabel(id):gsub("%[(.-)%]", "%1")) end

-- La chance qu'une fabrication de cette recette donne un point au personnage connecté (glossaire de Maîtrise, Chance d'un
-- point) : 1 jusqu'au jaune, puis en ligne droite jusqu'à 0 au gris ; et sa couleur (« orange », « jaune », « vert »,
-- « gris », « plafond » : le métier est à son maximum, plus aucun point avant le rang suivant, ou « tard » : le niveau ne
-- permet pas encore d'apprendre la recette, de clé cle, qu'il ne connaît pas), son niveau. nil si le
-- personnage n'a pas ce métier ou si les seuils de la recette ne sont pas connus.
-- ponytail: la formule de Maîtrise (Route.lua, chance et couleur), recopiée ; au socle au troisième usage.
function ns.chancePoint(recette, cle)
  local m = recette and recette.profession and (lib.Metiers() or {})[recette.profession]
  local s, y, g = m and m.rang, recette and recette.yellow, recette and recette.grey
  if not (s and y and g) then return nil end
  if s >= g then return 0, "gris", s end
  if (m.max or 0) > 0 and s >= m.max then return 0, "plafond", s end
  if (recette.level or 0) > s and not (m.connues and m.connues[cle]) then return 0, "tard", s end
  if y == 0 or s < y then return 1, "orange", s end
  return (g - s) / (g - y), s < (y + g) / 2 and "jaune" or "vert", s
end
-- « 85 % », « à 210 » pour une recette pas encore à son niveau, nil sans chance connue.
function ns.texteChance(recette, cle)
  local p, couleur = ns.chancePoint(recette, cle)
  if couleur == "tard" then return "à " .. recette.level, couleur end
  return p and ("%d %%"):format(math.floor(p * 100 + 0.5)), couleur
end
-- La phrase des bulles : « Un point : 85 % de chance (jaune, Forge 62 ; grise à 90) », ou pourquoi aucun ; nil si inconnue.
function ns.phraseChance(recette, cle)
  local texte, couleur = ns.texteChance(recette, cle)
  if not texte then return nil end
  local _, _, s = ns.chancePoint(recette, cle)
  local ou = ("%s %d"):format(recette.profession, s)
  if couleur == "gris" then return ("Aucun point : recette grise depuis %d (%s)"):format(recette.grey, ou) end
  if couleur == "tard" then return ("Pas encore : s'apprend à %s %d (tu es à %d)"):format(recette.profession, recette.level, s) end
  if couleur == "plafond" then return ("Aucun point : %s, ton maximum ; apprends le rang suivant chez un maître"):format(ou) end
  return ("Un point : %s de chance (%s, %s ; grise à %d)"):format(texte, couleur, ou, recette.grey)
end

-- Combien de fois les sacs permettent une fabrication (au plus f.fois) : ses composants seulement ; les outils et la
-- forge, le jeu le dit une fois sa fenêtre ouverte.
local function possible(f)
  local n = f.fois
  for _, rg in ipairs(f.recette.reagents or {}) do
    if rg.id then n = math.min(n, math.floor(C_Item.GetItemCount(rg.id) / rg.qty)) end
  end
  return n
end

-- Ce qu'il reste à fabriquer dans l'arbre d'un projet : { cle (la recette), recette, id (l'objet, nil pour un
-- enchantement), case (la clé de sa case : un objet peut en avoir deux, une ligne et un composant), fois }, du bas vers le haut (une case vient après les cases fabriquées qu'il lui faut), en changeant de
-- métier le moins possible : un métier fait d'affilée tout ce qui y est prêt (toutes les fontes, puis la Forge) ; au
-- changement, celui dont la série le finit, sinon la plus longue. Dans un métier, l'ordre qui donne le plus de points au
-- niveau du moment (rangs = { [métier] = niveau }, du connecté) : les jaunes et les vertes d'abord, celle qui devient grise
-- le plus tôt en tête (leur chance baisse à chaque point) ; puis les orange, qui donnent un point sûr et peuvent attendre ;
-- puis celles que le niveau ne permet pas encore d'apprendre ; les grises à la fin. Un composant passe avec ce qu'il sert,
-- s'il vient plus tôt ; mais ce que les sacs couvrent déjà en entier n'attend plus ses composants : ceux qui restent à faire
-- sont pour d'autres. Métier ou seuils inconnus : par le gris seul.
-- Mesuré contre l'optimum exact (1500 tirages, 2 ou 3 recettes) : 0,3 % des points perdus, 2 au pire ; par le gris
-- seul, 0,5 % et 6 au pire.
-- ponytail: glouton, pas le minimum exact de changements ; assez pour deux ou trois métiers.
local function urgence(recette, s, connue)
  local g, y = recette.grey, recette.yellow
  if not (g and s) then return g or math.huge end
  if s >= g then return 3e6 + g end
  if (recette.level or 0) > s and not connue then return 2e6 + g end
  if y and (y == 0 or s < y) then return 1e6 + g end
  return g
end
local function aFabriquer(res, rangs, connues)
  local out, de = {}, {}
  for i, n in ipairs(res.cases) do
    if n.made > 0 and type(n.recipeKey) == "number" then
      local f = { cle = n.recipeKey, recette = n.recipe, id = n.id, case = n.key, fois = n.crafts, enfants = n.children }
      out[#out + 1], de[n] = f, f
    end
  end
  for _, r in ipairs(res.roots) do -- un enchantement : pas de case, seulement ses composants
    if r.fabrication and not r.id and type(r.recipeKey) == "number" then
      local enfants = {}
      for _, part in ipairs(r.parts) do enfants[#enfants + 1] = res.caseDe["I" .. part.id] end
      out[#out + 1] = { cle = r.recipeKey, recette = r.recipe, fois = r.crafts, enfants = enfants }
    end
  end
  for i, f in ipairs(out) do f.rang, f.gris = i, urgence(f.recette, rangs[f.recette.profession], connues[f.cle]) end
  for _, f in ipairs(out) do if possible(f) >= f.fois then f.enfants = {} end end -- tout est dans les sacs
  local change = true
  while change do -- finit : une urgence ne fait que baisser, vers l'un de ceux de la liste
    change = false
    for _, f in ipairs(out) do
      for _, c in ipairs(f.enfants) do
        local g = de[c]
        if g and g.gris > f.gris then g.gris, change = f.gris, true end
      end
    end
  end
  table.sort(out, function(a, b)
    if a.gris ~= b.gris then return a.gris < b.gris end
    return a.rang < b.rang
  end)
  local fait, ordre = {}, {}
  local function prete(f, pris)
    for _, c in ipairs(f.enfants) do
      local g = de[c]
      if g and not fait[g] and not (pris and pris[g]) then return false end
    end
    return true
  end
  local function serie(m) -- ce qu'on fait d'affilée dans le métier m : à chaque fois, la première prête de out
    local pris, s, ajout = {}, {}, true
    while ajout do
      ajout = false
      for _, f in ipairs(out) do
        if not fait[f] and not pris[f] and f.recette.profession == m and prete(f, pris) then
          pris[f], s[#s + 1], ajout = true, f, true
          break
        end
      end
    end
    return s
  end
  -- À chaque changement : le métier dont la série le finit (on n'y reviendra pas), sinon la plus longue.
  while #ordre < #out do
    local meilleure, score, vu = nil, -1, {}
    for _, f in ipairs(out) do
      local m = f.recette.profession
      if not fait[f] and not vu[m or ""] and prete(f) then
        vu[m or ""] = true
        local s, reste = serie(m), 0
        for _, g in ipairs(out) do if not fait[g] and g.recette.profession == m then reste = reste + 1 end end
        local sc = #s + (#s == reste and #out or 0)
        if sc > score then meilleure, score = s, sc end
      end
    end
    if not meilleure then -- boucle : coupée
      for _, f in ipairs(out) do if not fait[f] then meilleure = { f } break end end
    end
    for _, f in ipairs(meilleure) do fait[f], ordre[#ordre + 1] = true, f end
  end
  for _, f in ipairs(ordre) do f.enfants, f.rang, f.gris = nil, nil, nil end
  return ordre
end

-- Pourquoi une recette apprise ne se fait pas : le premier composant qui manque dans les sacs (un objet), sinon le premier
-- outil ou lieu requis absent (un nom), sinon nil.
local function manque(f)
  for _, rg in ipairs(f.recette.reagents or {}) do
    if rg.id and C_Item.GetItemCount(rg.id) < rg.qty then return nom(rg.id) end
  end
  local T = C_TradeSkillUI
  local ok, req = pcall(T.GetRecipeRequirements, f.cle)
  for _, r in ipairs(ok and type(req) == "table" and req or {}) do
    if type(r) == "table" and r.met == false and r.name then return r.name end
  end
end

-- L'état d'une fabrication, la fenêtre de son métier ouverte : "pret" (n = ce qu'on peut faire d'un coup, au plus fois),
-- "atelier" (f.atelier : l'atelier ou l'outil que le jeu dit absent, GetRecipeRequirements, son nom tel quel ; le jeu
-- refuserait), "manque" (et le premier manque), "inconnue" (ce perso ne l'a pas apprise). Le jeu ne dit rien : rien de deviné.
local function etatOuvert(f)
  local T = C_TradeSkillUI
  local info = T.GetRecipeInfo(f.cle)
  if not (info and info.learned) then f.etat = "inconnue" return f end
  local ok, req = pcall(T.GetRecipeRequirements, f.cle)
  for _, r in ipairs(ok and type(req) == "table" and req or {}) do
    if type(r) == "table" and r.met == false and r.name then f.etat, f.atelier = "atelier", r.name return f end
  end
  local n = T.GetCraftableCount(f.cle) or 0
  if n > 0 then f.etat, f.n = "pret", math.min(n, f.fois) else f.etat, f.manque = "manque", manque(f) end
  return f
end

-- La Lettre du projet (CONTEXT.md, Lettre.lua) : la fabrication f demande un métier que le personnage connecté n'a pas.
-- f.etat = "personne" (aucun de mes personnages ne l'a), "lettre" (f.a le destinataire, f.lettres ce qui part, de 12 pièces
-- jointes au plus ; f.suivante : il détient déjà quelque chose du projet, une lettre est partie) ou "envoye" (plus rien à
-- lui envoyer, et il détient quelque chose du projet) ; rien à envoyer ni chez lui : f.etat reste nil (« Il manque »).
-- L'arbre est celui des Besoins (sans la part confiée) ; ce que le destinataire détient : ses sacs, sa banque et son
-- courrier relevés, lettres envoyées comprises (le socle les met à son courrier dès l'envoi).
local function lettre(f, artisans, moi)
  local factions = {}
  for _, p in ipairs(AzerothCommune.Personnages()) do factions[p.guid] = p.faction end
  f.a = ns.destinataireLettre(f.recette.profession, artisans, moi, factions)
  if not f.a then f.etat = "personne" return end
  f.lettres, f.suivante = ns.contenuLettre(ns.besoinsArbre(f.p), ns.emplacementsDesSacs(), ns.detenuPar(f.a.key))
  if #f.lettres > 0 then f.etat = "lettre" elseif f.suivante then f.etat = "envoye" end
end

-- La prochaine fabrication du projet p (celui affiché), tous métiers, dans
-- l'ordre de aFabriquer ; la première que les composants des sacs permettent, celles du métier ouvert d'abord (on ne
-- quitte pas sa fenêtre tant qu'elle a de quoi faire). Fenêtre de son métier ouverte (metier) : le
-- jeu la confirme (etatOuvert) ; sinon etat = "ouvrir" (n = ce que les sacs permettent). Aucune : la première, etat =
-- "manque". Rien à fabriquer : nil, et fini = true quand les objets du projet sont tous là.
-- Les fabrications d'un métier que le personnage connecté a passent d'abord ; la première d'un métier qu'il n'a pas :
-- la Lettre du projet (lettre, plus haut).
-- ponytail: l'arbre est recalculé ici, en plus du dessin de la fenêtre ; à partager si ça se sent.
function ns.prochaineDuProjet(p, metier)
  local res = ns.projetArbre(p, nil, ns.apportsEmplacement(p))
  local artisans, moi, miens, connues = ns.crafters(), UnitGUID("player"), {}, {}
  for _, c in ipairs(artisans) do if c.key == moi then miens, connues = c.ranks, c.known end end
  -- Aucun métier relevé pour le personnage connecté : rien n'est déduit, tout est à lui comme avant (« Ouvre Forge »).
  -- Relevé sans aucun métier (un personnage de négoce) : rien n'est à lui, c'est lui qui envoie.
  local sansReleve = AzerothCommune.Metiers(moi) == nil
  local function mien(recette) return sansReleve or not recette.profession or miens[recette.profession] ~= nil end
  -- Une recette pas apprise dont le patron est dans les sacs : l'apprendre d'abord (etat = "apprendre", f.patron l'objet ;
  -- le bouton l'utilise). Apprise, le patron quitte les sacs et l'étape passe d'elle-même.
  -- ponytail: pas pour un enchantement sans case (racine sans objet) ; il reste « Recette inconnue ».
  for _, n in ipairs(res.cases) do
    local patron = n.made > 0 and n.unknown and n.recipe and mien(n.recipe) and ns.patronEnSac(n.recipe)
    if patron then return { etat = "apprendre", patron = patron, recette = n.recipe, id = n.id, case = n.key, p = p } end
  end
  local liste = aFabriquer(res, miens, connues)
  if metier then
    local inconnue -- une recette pas apprise n'arrête pas celles qu'on sait faire
    for _, f in ipairs(liste) do
      if f.recette.profession == metier and possible(f) > 0 then
        f.p = p
        if etatOuvert(f).etat ~= "inconnue" then return f end
        inconnue = inconnue or f
      end
    end
    if inconnue then return inconnue end
  end
  local autre -- la première que les sacs permettent, d'un métier que je n'ai pas
  for _, f in ipairs(liste) do
    local n = possible(f)
    if n > 0 and mien(f.recette) then f.p, f.etat, f.n = p, "ouvrir", n return f end
    if n > 0 then autre = autre or f end
  end
  local f = autre or liste[1]
  if not f then return nil, ns.projetFini(res) end
  f.p = p
  if not mien(f.recette) then lettre(f, artisans, moi) end
  if not f.etat then f.etat, f.manque = "manque", manque(f) end
  return f
end

-- Les objets du projet sont tous là (rien à acheter ni à fabriquer pour eux) : « Tout est fabriqué » sur sa ligne.
function ns.projetFini(res)
  if #res.roots == 0 then return false end
  for _, c in ipairs(res.cases) do if c.kind == "target" and (c.need > 0 or c.made > 0) then return false end end
  return true
end

-- « 4 × Barre d'étain » : les objets que n fabrications donnent ; un enchantement, n × son nom.
local function combien(f, n)
  if f.id then return ("%d × %s"):format(n * math.max(1, f.recette.made_min or 1), nom(f.id)) end
  return ("%d × %s"):format(n, f.recette.name or "?")
end

-- « la Forge », « le Minage », « l'Alchimie » : le métier dans une phrase.
local MASCULINS = { Minage = true, ["Travail du cuir"] = true, Secourisme = true, ["Dépeçage"] = true }
local function leMetier(m)
  if not m then return "ce métier" end
  if m:find("^[AEIOUH]") or m:find("^É") then return "l'" .. m end
  return (MASCULINS[m] and "le " or "la ") .. m
end

-- La phrase de la bulle du bouton d'action : la prochaine action et son nombre, ou pourquoi rien ; e = la fabrication en cours.
function ns.texteToutFabriquer(f, fini, e)
  if e then return ("%s %d/%d…"):format(e.nom, e.fait * e.per, e.n * e.per) end
  if not f then return fini and "Tout est fabriqué" or "Rien à fabriquer" end
  if f.etat == "apprendre" then return ("Apprendre %s avec %s"):format(f.recette.name or "?", nom(f.patron)) end
  if f.etat == "pret" then return "Fabriquer " .. combien(f, f.n) end
  if f.etat == "ouvrir" then return ("Ouvrir %s : %s"):format(f.recette.profession or "son métier", combien(f, f.n)) end
  if f.etat == "inconnue" then return "Recette inconnue : " .. (f.recette.name or "?") end
  if f.etat == "atelier" then return ("Requiert %s pour fabriquer %s : approche-toi de l'atelier (ou prends l'outil)"):format(f.atelier, combien(f, f.n or f.fois)) end
  if f.etat == "personne" then return ("Aucun de tes personnages n'a %s, qu'il faut pour %s"):format(leMetier(f.recette.profession), combien(f, f.fois)) end
  if f.etat == "envoye" then return ("Tout ce qu'il faut est parti chez %s, qui a %s : la suite avec ce personnage"):format(f.a.name, leMetier(f.recette.profession)) end
  if f.etat == "lettre" then
    local n = 0
    for _, l in ipairs(f.lettres) do n = n + #l end
    return ("Lettre du projet pour %s, qui a %s : %d pièce%s jointe%s%s"):format(f.a.name, leMetier(f.recette.profession), n,
      n > 1 and "s" or "", n > 1 and "s" or "", #f.lettres > 1 and (", en %d lettres"):format(#f.lettres) or "")
  end
  if f.manque then return ("Il manque %s pour %s"):format(f.manque, combien(f, f.fois)) end
  return "Il manque de quoi faire " .. combien(f, f.fois)
end

-- Le libellé du bouton d'action : la prochaine fabrication et ce qu'il en reste à faire (« Silex à aiguiser ×7 », en
-- objets) et la chance d'un point (« · point : 85 % »), « Ouvre Forge », ou pourquoi rien ; e = la fabrication en cours (« Barre de bronze 2/4… »). La phrase entière
-- va dans sa bulle (texteToutFabriquer). La Lettre du projet (#49), au prénom du destinataire : boite = la boîte aux lettres
-- est ouverte ; avis = ce que la pose de la lettre a à dire (en cours, pièces non jointes), à la place du libellé.
function ns.texteBouton(f, e, boite, avis)
  if e then return ("%s %d/%d…"):format(e.nom, e.fait * e.per, e.n * e.per) end
  if not f then return "Rien à fabriquer" end
  if f.etat == "apprendre" then return "Apprendre : " .. (f.recette.name or "?") end
  if f.etat == "ouvrir" then return "Ouvre " .. (f.recette.profession or "son métier") end
  if f.etat == "inconnue" then return "Recette inconnue : " .. (f.recette.name or "?") end
  if f.etat == "atelier" then return "Requiert : " .. f.atelier end
  if f.etat == "manque" then return "Il manque " .. (f.manque or "un composant") end
  if f.etat == "personne" then return "Personne n'a " .. leMetier(f.recette.profession) end
  if f.etat == "envoye" then return "Envoyé à " .. ns.prenom(f.a.key) end
  if f.etat == "lettre" then
    if not boite then return ("À envoyer à %s (boîte aux lettres)"):format(ns.prenom(f.a.key)) end
    return avis or (f.partie and "Lettre suivante pour " or "Préparer la lettre pour ") .. ns.prenom(f.a.key)
  end
  local per = f.id and math.max(1, f.recette.made_min or 1) or 1
  local chance, couleur = ns.texteChance(f.recette, f.cle)
  chance = chance and couleur ~= "tard" and ((couleur == "gris" or couleur == "plafond") and " · aucun point" or " · point : " .. chance) or ""
  return ("%s ×%d%s"):format(f.id and nom(f.id) or f.recette.name or "?", f.fois * per, chance)
end

local function metierOuvert()
  local T = C_TradeSkillUI
  if not (T and T.GetBaseProfessionInfo) then return end
  if (T.IsTradeSkillLinked and T.IsTradeSkillLinked()) or (T.IsTradeSkillGuild and T.IsTradeSkillGuild())
    or (T.IsNPCCrafting and T.IsNPCCrafting()) then return end -- le métier d'un autre
  local p = T.GetBaseProfessionInfo()
  return p and p.professionName ~= "" and p.professionName or nil
end

---------------------------------------------------------------------------------------------------
-- Le bouton d'action en Fabriquer (frame.action de Fenetre.lua, en bas de la grande vue) : guider sans réfléchir, quoi
-- fabriquer, combien, dans quelle fenêtre ; la case de la prochaine fabrication cerclée d'ambre. Pendant une
-- fabrication, le bouton compte (« Barre de bronze 2/4… », grisé) et ne prend pas de second clic, la barre de la case
-- avance cran par cran (Fenetre.lua) ; finie, il passe tout seul à la suivante. La fenêtre du métier fermée :
-- « Ouvre <métier> », car l'ouvrir est une action protégée (CastSpell) : c'est un bouton sécurisé dont la macro lance le
-- métier. Ses attributs ne s'écrivent que hors combat ; en combat il quitte la fenêtre (un enfant protégé la rendrait
-- protégée : ni fermée ni déplacée en combat) et y revient à la sortie.
local tf, tfF, encours
-- La boîte aux lettres ouverte (MAIL_SHOW … MAIL_CLOSED) ; une pose en cours ; l'avis de la dernière pose : { p (son
-- projet : il ne s'affiche que là), texte, prete (des pièces sont dans la lettre du jeu : plus de clic avant l'envoi) }.
local boiteVue, pose, avis
local parties = {} -- [projet] = true : une lettre de ce projet est partie depuis le chargement (« Lettre suivante »)
-- La boîte est ouverte : la fenêtre du jeu le dit (lue à l'instant, pas déduite d'un événement : en jeu le 30/11, le bouton
-- restait sur « boîte aux lettres » boîte ouverte) ; sans elle, MAIL_SHOW … MAIL_CLOSED.
local function boiteOuverte()
  if MailFrame and MailFrame.IsShown then return MailFrame:IsShown() and true or false end
  return boiteVue or false
end
local function enCombat() return InCombatLockdown and InCombatLockdown() end
local function enIncantation() return UnitCastingInfo and UnitCastingInfo("player") ~= nil end
local OR = { 1.00, 0.82, 0.00 } -- le doré des textes du jeu

-- La part « à fabriquer » de la barre de la case en crans, un par fabrication. ponytail: au-delà de 20, sur les 142 px de
-- la barre, les séparations ne se lisent plus (moins de 7 px par cran) : une barre continue.
function ns.crans(n) return n <= 20 and n or 0 end

-- La part faite (0 à 1) de l'incantation en cours de la fabrication e, lue comme la barre d'incantation du jeu
-- (UnitCastingInfo : début et fin en ms). Secrète, absente ou une autre : 0, le cran se remplit d'un coup à la fin
-- (UNIT_SPELLCAST_SUCCEEDED). Aucune opération sur une valeur secrète : issecretvalue d'abord.
local function partEnCours(e)
  if not UnitCastingInfo then return 0 end
  local _, _, _, debut, fin, _, _, _, sort = UnitCastingInfo("player")
  local secret = issecretvalue and (issecretvalue(debut) or issecretvalue(fin) or issecretvalue(sort))
  if not secret and type(debut) == "number" and type(fin) == "number" and sort == e.cle and fin > debut then
    return math.min(1, math.max(0, (GetTime() * 1000 - debut) / (fin - debut)))
  end
  return 0
end

-- Le remplissage (0 à 1) : les fabrications finies, plus la part de l'incantation en cours.
function ns.avancement(e) return math.min(1, (e.fait + partEnCours(e)) / e.n) end

-- Le compte à rebours de la fabrication en cours (la case, l'étape et la ligne du projet, chaque seconde, Fenetre.lua) :
-- ce qu'il lui reste (fabrications restantes × cast, moins la part faite de l'incantation en cours) et ce qui est déjà
-- écoulé de l'incantation en cours, en secondes ; nil sans temps connu (recette sans cast).
-- ponytail: même source que la barre ; incantation secrète, le compte tombe d'un cast à chaque fabrication finie.
function ns.resteEnCours(e)
  if not (e and e.cast) then return nil end
  local part = partEnCours(e)
  return math.max(0, e.n - e.fait - part) * e.cast, part * e.cast
end

-- La fabrication lancée par le bouton d'action, nil une fois finie : { p (le projet), case (sa clé), cle, n fabrications, per objets chacune, fait,
-- cast (secondes, nil si inconnu) }.
-- La case de son objet en dessine l'avancement (Fenetre.lua, sa barre).
function ns.fabricationEnCours()
  -- ponytail: fin sans événement (le jeu refuse sans incantation) : 3 s sans fonte ni incantation, la fabrication est finie.
  if encours and (encours.fait >= encours.n or (not enIncantation() and GetTime() - encours.t > 3)) then encours = nil end
  return encours
end

-- Clic, boîte ouverte : la première lettre dans la lettre du jeu (ns.poserLettre), au nom entier du destinataire (au
-- prénom seul, le serveur répond « Aucun joueur nommé … ») ; le reste au clic suivant, une fois celle-ci envoyée par le
-- joueur. Posée : « Lettre prête : clique Envoyer », grisé (un second clic reprendrait des piles déjà jointes) ; des pièces
-- non jointes : dit sur le bouton, elles reviennent dans la lettre suivante ; aucune jointe : le clic réessaie. L'avis
-- tombe à l'envoi ou quand la boîte se ferme (la pose s'arrête alors d'elle-même).
local function preparer(f)
  local pieces = f.lettres[1]
  pose, avis = true, { p = f.p, texte = "Lettre en préparation…" }
  ns.poserLettre(f.a.name, f.p.name, pieces, boiteOuverte, function(rates, raison)
    pose = false
    local n = #rates
    local s = n > 1 and "s" or ""
    local detail = {} -- pour la bulle : « Silex à aiguiser lourd ×2 : pile coupée pas jointe »
    for _, r in ipairs(not raison and rates or {}) do
      detail[#detail + 1] = ("%s ×%d : %s"):format(nom(r.id), r.n, r.raison or "pas jointe")
    end
    avis = { p = f.p, prete = not raison and n < #pieces, detail = detail,
      texte = raison or n == 0 and "Lettre prête : clique Envoyer"
        or ("%d pièce%s non jointe%s%s"):format(n, s, s, n < #pieces and " : clique Envoyer" or "") }
    ns.refreshCraftWindow()
  end)
  ns.refreshCraftWindow()
end
-- L'avis de la pose, s'il est celui du projet de la fabrication f. « Lettre prête » ne tient que tant que la lettre du jeu
-- porte une pièce jointe : vidée à la main, annulée ou refusée par le jeu, le bouton repropose de la préparer.
local function avisDe(f)
  if avis and avis.prete and GetSendMailItem then
    local jointe
    for i = 1, ATTACHMENTS_MAX_SEND or 12 do jointe = jointe or GetSendMailItem(i) end
    if not jointe then avis = nil end
  end
  return avis and f and avis.p == f.p and avis or nil
end

local function lancer(_, souris)
  local f = tfF
  if f and f.etat == "lettre" then
    if boiteOuverte() and not pose and not encours and not (avisDe(f) or {}).prete then preparer(f) end
    return
  end
  if encours or not (f and f.etat == "pret") then return end -- en cours, ou « Ouvre » (la macro s'en charge)
  local n = souris == "RightButton" and f.n or 1 -- clic : une ; clic droit : tout ce que les sacs permettent
  encours = { cle = f.cle, p = f.p, case = f.case, nom = f.id and nom(f.id) or f.recette.name or "?",
    per = f.id and math.max(1, f.recette.made_min or 1) or 1, n = n, fait = 0, t = GetTime(), cast = f.recette.cast }
  C_TradeSkillUI.CraftRecipe(f.cle, n)
  C_Timer.After(3.5, ns.refreshCraftWindow)
  ns.refreshCraftWindow()
end

local function construireTout(parent) -- hors combat seulement : un bouton sécurisé ne se crée ni ne s'ancre en combat
  tf = lib.Bouton(parent, "ComposantsToutFabriquer", "SecureActionButtonTemplate")
  tf:Principal()
  local t = tf:GetFontString()
  t:ClearAllPoints(); t:SetPoint("LEFT", 8, 0); t:SetPoint("RIGHT", -8, 0); t:SetWordWrap(false)
  -- les deux sens, selon ActionButtonUseKeyDown ; lancer ne part qu'une fois (encours)
  tf:RegisterForClicks("LeftButtonDown", "LeftButtonUp", "RightButtonDown", "RightButtonUp")
  tf:SetAttribute("useOnKeyDown", GetCVarBool and GetCVarBool("ActionButtonUseKeyDown") or false)
  tf:SetMotionScriptsWhileDisabled(true) -- la bulle dit aussi pourquoi il est grisé
  tf:SetScript("PostClick", lancer)
  tf:SetScript("OnEnter", function(self)
    if not tfF then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
    GameTooltip:AddLine("Prochaine fabrication du projet", OR[1], OR[2], OR[3])
    GameTooltip:AddLine(ns.texteToutFabriquer(tfF, nil, encours), 1, 1, 1, true)
    local chance = ns.phraseChance(tfF.recette, tfF.cle)
    if chance then GameTooltip:AddLine(chance, 1, 0.82, 0, true) end
    if tfF.etat == "ouvrir" and not encours then GameTooltip:AddLine("Clic : ouvre la fenêtre du métier", 0.6, 0.6, 0.6, true)
    elseif tfF.etat == "apprendre" and not encours then GameTooltip:AddLine("Clic : utilise le patron", 0.6, 0.6, 0.6, true)
    elseif tfF.etat == "lettre" and not encours then
      if avisDe(tfF) then GameTooltip:AddLine(avisDe(tfF).texte, 1, 0.82, 0, true) end
      for _, l in ipairs(avisDe(tfF) and avisDe(tfF).detail or {}) do GameTooltip:AddLine(l, 1, 0.82, 0, true) end
      GameTooltip:AddLine(boiteOuverte() and "Clic : remplit la lettre du jeu ; c'est toi qui cliques Envoyer"
        or "Ouvre une boîte aux lettres : le bouton remplira la lettre", 0.6, 0.6, 0.6, true)
    elseif tfF.etat == "pret" and not encours then
      GameTooltip:AddLine("Clic : une fabrication", 0.6, 0.6, 0.6)
      GameTooltip:AddLine(("Clic droit : tout ce que tes sacs permettent (%d)"):format(tfF.n), 0.6, 0.6, 0.6)
    end
    GameTooltip:Show()
  end)
  tf:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- La case de la prochaine fabrication, en ambre (seulement cerclée de taupe si rien n'est possible) ; une seule à la fois.
local cerclee
-- Aussi après remplirCase (Fenetre.lua), qui remet la case à neuf : en combat, rien ne la cerclerait à nouveau.
function ns.entourer(c)
  if not c.cerclee then return end
  c:Fond(c.cerclee == "ambre" and "ambre_pale" or "carte")
  c:Bord(c.cerclee)
end
local function cercler(c, possible)
  if cerclee and cerclee ~= c then
    cerclee.cerclee = nil
    cerclee:Fond("carte")
    cerclee:Choisie(cerclee.choisie) -- son bord à elle
  end
  cerclee = c
  if not c then return end
  c.cerclee = possible and "ambre" or "taupe"
  ns.entourer(c)
end
ns.cerclee = function() return cerclee end -- (lu par les tests)

-- Appelé à la fin de chaque dessin de l'arbre (Fenetre.lua) : carteDe(f) = la case affichée de cette fabrication. Seulement en
-- phase Fabriquer (CONTEXT.md, Prochaine fabrication) : en Préparer on choisit encore ses cases, en Fini c'est « Clore ».
function ns.rafraichirToutFabriquer(carteDe)
  if enCombat() then return end -- en combat : refait à la sortie (PLAYER_REGEN_ENABLED)
  ns.fabricationEnCours()
  local p, fenetre = ns.projetCourant(), ComposantsFrame
  local enFabriquer = ns.phase(p) == "fabriquer"
  local f = enFabriquer and ns.prochaineDuProjet(p, ProfessionsFrame and ProfessionsFrame:IsShown() and metierOuvert() or nil) or nil
  if f then f.partie = parties[f.p] end -- pas « il détient déjà quelque chose » : son propre stock ne fait pas une lettre partie
  tfF = f
  local case = carteDe(encours or f)
  if not (enFabriquer and fenetre and fenetre.action) then
    if tf then tf:Hide() end
    cercler(nil)
    return
  end
  if not tf then construireTout(fenetre) end
  local ouvrir = f and f.etat == "ouvrir" and not encours
  local apprendre = f and f.etat == "apprendre" and not encours -- utiliser un objet est protégé : la macro du bouton sécurisé
  local a = avisDe(f)
  local actif = encours or ouvrir or apprendre
    or (f and (f.etat == "pret" or f.etat == "lettre" and boiteOuverte() and not pose and not (a and a.prete)))
  tf:SetText(ns.texteBouton(f, encours, boiteOuverte(), a and a.texte))
  tf:SetAttribute("type", (ouvrir or apprendre) and "macro" or nil)
  tf:SetAttribute("macrotext", ouvrir and ("/cast " .. f.recette.profession) or apprendre and ("/use item:" .. f.patron) or nil)
  tf:SetEnabled((actif and not encours) and true or false)
  tf:SetDisabledFontObject(encours and "CarnetBouton" or "CarnetBoutonInactif") -- l'avancement se lit
  tf:SetParent(fenetre)
  tf:ClearAllPoints()
  tf:SetPoint("BOTTOMRIGHT", fenetre.action)
  tf:SetSize(math.min(340, math.max(140, tf:GetTextWidth() + 30)), 24)
  tf:Show()
  cercler(case, actif)
end

-- Fenêtre de métier ouverte ou mise à jour, sacs changés (une fabrication finie), projet changé : au plus une fois par
-- image d'événements.
local prevu
local function bientot()
  if prevu then return end
  prevu = true
  C_Timer.After(0.2, function() prevu = false; ns.refreshCraftWindow() end)
end
local ev = CreateFrame("Frame")
for _, e in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_CLOSE", "BAG_UPDATE_DELAYED",
  "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "MAIL_SHOW", "MAIL_CLOSED", "MAIL_SEND_INFO_UPDATE", "MAIL_FAILED" }) do pcall(ev.RegisterEvent, ev, e) end
for _, e in ipairs({ "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_STOP" }) do
  ev:RegisterUnitEvent(e, "player")
end
ev:SetScript("OnEvent", function(_, e, _, _, sort)
  if e == "MAIL_SHOW" then boiteVue = true elseif e == "MAIL_CLOSED" then boiteVue, pose, avis = false, false, nil end
  if e == "PLAYER_REGEN_DISABLED" then -- juste avant le verrou du combat : encore permis
    if tf then tf:Hide(); tf:ClearAllPoints(); tf:SetParent(UIParent) end
    return
  end
  -- Une fabrication réussie compte pour son projet, lancée d'ici ou par « Créer » du jeu (ns.compterFabrication, Projet.lua).
  if e == "UNIT_SPELLCAST_SUCCEEDED" then ns.compterFabrication(sort) end
  if encours and sort == encours.cle then -- l'avancement de la fabrication lancée
    if e == "UNIT_SPELLCAST_SUCCEEDED" then
      encours.fait, encours.t = encours.fait + 1, GetTime()
      C_Timer.After(3.5, bientot)
    elseif e ~= "UNIT_SPELLCAST_STOP" then
      encours = nil -- interrompue, refusée
    end
  end
  bientot()
end)
ns.quandChange(bientot)
lib.QuandChange("Metiers", bientot) -- un point gagné : les chances et l'ordre suivent
-- La boîte montrée ou cachée redessine le bouton, quel que soit l'événement que le jeu envoie ; cachée, la pose et son avis tombent.
if MailFrame and MailFrame.HookScript then
  MailFrame:HookScript("OnShow", bientot)
  MailFrame:HookScript("OnHide", function() pose, avis = false, nil; bientot() end)
end
-- Une lettre dont le jeu confirme l'envoi (socle, AzerothCommune#119) : elle est déjà au courrier relevé du destinataire,
-- les Besoins et l'arbre se redessinent (les pièces sont chez « autres persos », rien à racheter) et la liste d'achats suit.
AzerothCommune:QuandLettreEnvoyee(function()
  if avis then parties[avis.p] = true end
  avis = nil
  ns.refreshNeeds()
  ns.refreshCraftWindow()
  ns.besoinsChanges()
end)
