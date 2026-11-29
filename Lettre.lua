-- Composants, la Lettre du projet (CONTEXT.md, #49) : quand la Prochaine fabrication demande un métier que le personnage
-- connecté n'a pas, ce que le reste de l'arbre prend dans ses sacs part chez celui de mes personnages qui a ce métier. Ici :
-- le destinataire et le contenu (fonctions pures), la lecture des sacs par emplacement, et la pose dans la lettre du jeu
-- (une seule fonction). Le bouton d'action de Fabriquer (Fabriquer.lua) la nomme et la remplit ; le joueur clique Envoyer.
local _, ns = ...

local PIECES = 12 -- pièces jointes par lettre (ATTACHMENTS_MAX_SEND)

-- Le destinataire : parmi les artisans (ns.crafters()), celui qui a le métier au niveau le plus haut, le personnage
-- connecté (moi, son GUID) exclu ; à niveau égal, le premier de la liste (par nom). Pas besoin qu'il connaisse la
-- recette. Seulement un personnage à qui le courrier arrive : du même royaume (GUID « Player-<royaume>- », comme le socle),
-- de la même faction quand les fiches la donnent (factions = { [GUID] = « Alliance » | « Horde » }), et dont le prénom
-- est connu (pas « ? »). Personne : nil.
function ns.destinataireLettre(metier, artisans, moi, factions)
  local a, royaume = nil, moi:match("^Player%-(%d+)%-")
  factions = factions or {}
  for _, c in ipairs(artisans) do
    local faction = factions[c.key]
    if c.key ~= moi and c.ranks[metier] and c.name ~= "?" and c.key:match("^Player%-(%d+)%-") == royaume
      and not (faction and factions[moi] and faction ~= factions[moi]) and (not a or c.ranks[metier] > a.ranks[metier]) then
      a = c
    end
  end
  return a
end

-- Ce qu'un personnage détient (sacs, banque, courrier relevés par le socle) : { [objet] = nombre }.
function ns.detenuPar(guid)
  local t, c = {}, ns.inventaires()[guid] or {}
  for _, lieu in ipairs({ "bags", "bank", "mail" }) do
    for _, sac in pairs(c[lieu] or {}) do
      for _, it in ipairs(sac.items or {}) do
        local id = it.id or tonumber(it.link and it.link:match("item:(%d+)"))
        if id then t[id] = (t[id] or 0) + (it.count or 1) end
      end
    end
  end
  return t
end

-- Le contenu : pour chaque case du reste de l'arbre res (celui des Besoins ; sauf les objets du projet eux-mêmes, déjà
-- faits, et la part confiée à un autre, res.horsBesoins), la part « sacs » que le calcul prend (have[1] : jamais la pile
-- entière, une ligne incomplète part avec ce qu'il y a), bornée par ce qui manque encore au destinataire : ce qu'il faut
-- de la case moins ce qu'il détient déjà (chez = { [objet] = nombre }, ns.detenuPar) ; le calcul puise dans les sacs avant
-- les autres personnages, un surplus des sacs ne doit pas repartir. Plus un exemplaire du patron de chaque recette du
-- projet présent dans les sacs, s'il ne l'a pas. emplacements = { { sac, emplacement, id, count }, … } (les sacs,
-- ns.emplacementsDesSacs). Une pièce jointe = une pile d'un emplacement : { sac, emplacement, id, n, pile (ce que
-- l'emplacement contient : n < pile, la pile est à couper) } ; une quantité qui dépasse une pile en prend plusieurs.
-- Rend les lettres, de 12 pièces au plus : { { pièce, … }, … }, et si le destinataire détient déjà quelque chose du projet.
-- ponytail: le patron d'un enchantement sans case (racine sans objet) n'est pas joint.
function ns.contenuLettre(res, emplacements, chez)
  local veut, ordre, detient, hors = {}, {}, false, res.horsBesoins or {}
  chez = chez or {}
  local function ajouter(id, n, besoin)
    if veut[id] then return end
    local a = chez[id] or 0
    detient = detient or (besoin > 0 and a > 0)
    n = math.min(n, math.max(0, besoin - a))
    if n > 0 then veut[id], ordre[#ordre + 1] = n, id end
  end
  for _, n in ipairs(res.cases) do
    if n.kind ~= "target" and not hors[n] then ajouter(n.id, n.have[1], n.qty - n.made) end
  end
  for _, n in ipairs(res.cases) do
    local patron = n.made > 0 and not hors[n] and n.recipe and (n.recipe.patron or ns.recipeItem(n.recipe.name or ""))
    if patron then ajouter(patron, 1, 1) end
  end
  local lettres, k = {}, 0
  for _, id in ipairs(ordre) do
    local reste = veut[id]
    for _, e in ipairs(emplacements) do
      if e.id == id and reste > 0 then
        local n = math.min(reste, e.count)
        reste, k = reste - n, k + 1
        local l = math.ceil(k / PIECES)
        lettres[l] = lettres[l] or {}
        table.insert(lettres[l], { sac = e.sac, emplacement = e.emplacement, id = id, n = n, pile = e.count })
      end
    end
  end
  return lettres, detient
end

-- Les sacs par emplacement, lus à l'instant (le socle les lit sans l'emplacement) ; un objet lié ne s'envoie pas.
function ns.emplacementsDesSacs()
  local out, C = {}, C_Container
  if not (C and C.GetContainerNumSlots and C.GetContainerItemInfo) then return out end
  for sac = 0, NUM_BAG_SLOTS or 4 do
    for e = 1, C.GetContainerNumSlots(sac) or 0 do
      local it = C.GetContainerItemInfo(sac, e)
      if it and it.itemID and not it.isBound then
        out[#out + 1] = { sac = sac, emplacement = e, id = it.itemID, count = it.stackCount or 1 }
      end
    end
  end
  return out
end

-- Pose une lettre dans la lettre du jeu, boîte aux lettres ouverte : l'onglet d'envoi, « À : » (nom = « Prénom Nom », la forme que
-- le serveur accepte ; modifiable ensuite), le
-- sujet, puis les pièces une par une (la pile au curseur, coupée s'il le faut, posée dans un emplacement libre de pièce
-- jointe). N'envoie jamais : le joueur clique Envoyer. Finie : fin(pièces non jointes, raison ou nil). Jamais d'erreur Lua :
-- un appel du jeu absent ou qui plante compte la pièce comme non jointe, et le curseur est vidé.
-- Garde-fous : l'emplacement de sac est relu avant d'être pris (le même objet, la même pile, pas verrouillé : les sacs
-- ont pu bouger depuis le calcul) ; posée, la pièce jointe est relue, et retirée si ce n'est pas l'objet ou la quantité
-- voulus. ouverte() = la boîte est encore ouverte (Fabriquer.lua) : fermée, ou une nouvelle pose commencée, celle-ci
-- s'arrête là, curseur vidé, sans appeler fin.
-- ponytail: rien de ceci n'est vérifié sur Forever (le source de sa boîte aux lettres n'est pas dans l'atelier), à voir en jeu :
--   * MailFrameTab_OnClick(nil, 2) ouvre l'onglet « Envoyer un message » ;
--   * SendMailNameEditBox / SendMailSubjectEditBox : les champs « À : » et « Objet : » ;
--   * vu en jeu le 30/11 : une pile entière se joint (PickupContainerItem + ClickSendMailItemButton) ; une part coupée au
--     curseur joint la pile ENTIÈRE : elle passe donc par un emplacement de sac libre ;
--   * C_Container.PickupContainerItem + ClickSendMailItemButton(i) hors d'un clic matériel (ici, le PostClick du bouton) ;
--   * GetSendMailItem(i) rend nom, objet, icône, nombre (nil pour un emplacement de pièce jointe vide) ;
--     ClickSendMailItemButton(i, true) retire la pièce i ; CursorHasItem() dit un curseur plein ;
--   * 0,3 s entre deux pièces suffit au verrou de l'objet ; sinon attendre MAIL_SEND_INFO_UPDATE ou ITEM_LOCK_CHANGED.
local tour = 0 -- la pose en cours : une nouvelle arrête la précédente
function ns.poserLettre(nom, sujet, pieces, ouverte, fin)
  local C = C_Container
  if not (SendMailNameEditBox and SendMailSubjectEditBox and ClickSendMailItemButton and GetSendMailItem and ClearCursor
    and C and C.GetContainerItemInfo and C.PickupContainerItem and C.SplitContainerItem) then
    return fin(pieces, "Lettre du jeu introuvable")
  end
  tour = tour + 1
  local monTour = tour
  if MailFrameTab_OnClick then pcall(MailFrameTab_OnClick, nil, 2) end
  if MailFrame and MailFrame.Raise then MailFrame:Raise() end -- la lettre passe devant (skill ui-addon)
  SendMailNameEditBox:SetText(nom)
  SendMailSubjectEditBox:SetText(sujet)
  local libres = {}
  for i = 1, ATTACHMENTS_MAX_SEND or PIECES do
    if not GetSendMailItem(i) then libres[#libres + 1] = i end
  end
  if #libres == 0 then return fin(pieces, "Lettre pleine : clique Envoyer") end
  -- rates : les pièces non jointes, { id, n, raison } (dites dans la bulle du bouton) ; libre : le rang du prochain
  -- emplacement de pièce jointe libre.
  local rates, libre = {}, 1
  local function rate(piece, raison) rates[#rates + 1] = { id = piece.id, n = piece.n, raison = raison } end
  local function poser(k)
    if monTour ~= tour or not ouverte() then return ClearCursor() end
    local piece, i = pieces[k], libres[libre]
    if not piece then return fin(rates) end
    if not i then
      for j = k, #pieces do rate(pieces[j], "lettre pleine") end
      return fin(rates)
    end
    local it = C.GetContainerItemInfo(piece.sac, piece.emplacement)
    if not (it and it.itemID == piece.id and it.stackCount == piece.pile and not it.isLocked) then
      rate(piece, it and it.isLocked and "pile verrouillée" or "sacs changés")
      return poser(k + 1)
    end
    ClearCursor()
    local coupe = piece.n < piece.pile
    local ok = true
    local voir
    -- Le jeu met un moment à montrer la pièce jointe : 1,5 s au plus.
    local essais = 0
    voir = function() -- la pièce jointe regardée toutes les 0,1 s, puis la suivante
      if monTour ~= tour or not ouverte() then return ClearCursor() end
      essais = essais + 1
      local nom, id, _, n = GetSendMailItem(i)
      if ok and not nom and essais < 15 then return C_Timer.After(0.1, voir) end
      if not ok or not nom then
        rate(piece, not ok and "refusée par le jeu" or "pas jointe")
      elseif (id and id ~= piece.id) or (n and n ~= piece.n) then -- pas ce qu'on voulait : retirée de la lettre
        pcall(ClickSendMailItemButton, i, true)
        rate(piece, "autre quantité")
      else
        libre = libre + 1
      end
      ClearCursor()
      poser(k + 1)
    end
    local function joindre(sac, emplacement)
      ok = pcall(function()
        C.PickupContainerItem(sac, emplacement)
        ClickSendMailItemButton(i)
      end)
      C_Timer.After(0.1, voir)
    end
    if not coupe then
      joindre(piece.sac, piece.emplacement)
    else
      -- Une pile à couper : Forever joint l'emplacement de sac ENTIER, même avec une part au curseur (en jeu le 30/11 : 1
      -- objet coupé d'une pile de 3, la pièce jointe en montrait 3). La part va donc d'abord dans un emplacement de sac
      -- libre, et c'est lui qu'on joint.
      local vs, ve
      for sac = 0, NUM_BAG_SLOTS or 4 do
        for e = 1, C.GetContainerNumSlots and C.GetContainerNumSlots(sac) or 0 do
          if not vs and not C.GetContainerItemInfo(sac, e) then vs, ve = sac, e end
        end
      end
      if not vs then
        rate(piece, "pas d'emplacement de sac libre pour couper la pile")
        return poser(k + 1)
      end
      local pose = pcall(function()
        C.SplitContainerItem(piece.sac, piece.emplacement, piece.n)
        C.PickupContainerItem(vs, ve)
      end)
      local essais = 0
      local function arrivee() -- la part est-elle dans son emplacement (le serveur répond) ? 2 s au plus
        if monTour ~= tour or not ouverte() then return ClearCursor() end
        essais = essais + 1
        local p = C.GetContainerItemInfo(vs, ve)
        if pose and p and p.itemID == piece.id and p.stackCount == piece.n and not p.isLocked then return joindre(vs, ve) end
        if pose and essais < 20 then return C_Timer.After(0.1, arrivee) end
        ClearCursor()
        rate(piece, "pile pas coupée (sac spécialisé ou refus du jeu)")
        poser(k + 1)
      end
      C_Timer.After(0.1, arrivee)
    end
  end
  poser(1)
end
