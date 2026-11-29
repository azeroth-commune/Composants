-- Composants, la Lettre du projet (CONTEXT.md, #49) : quand la Prochaine fabrication demande un métier que le personnage
-- connecté n'a pas, ce que le reste de l'arbre prend dans ses sacs part chez celui de mes personnages qui a ce métier. Ici :
-- le destinataire et le contenu (fonctions pures), la lecture des sacs par emplacement, et la pose dans la lettre du jeu
-- (une seule fonction). Le bouton d'action de Fabriquer (Fabriquer.lua) la nomme et la remplit ; le joueur clique Envoyer.
local _, ns = ...

local PIECES = 12 -- pièces jointes par lettre (ATTACHMENTS_MAX_SEND)

-- Le destinataire : parmi les artisans (ns.crafters()), celui qui a le métier au niveau le plus haut, le personnage
-- connecté (moi, son GUID) exclu ; à niveau égal, le premier de la liste (par nom). Pas besoin qu'il connaisse la
-- recette. Personne : nil.
function ns.destinataireLettre(metier, artisans, moi)
  local a
  for _, c in ipairs(artisans) do
    if c.key ~= moi and c.ranks[metier] and (not a or c.ranks[metier] > a.ranks[metier]) then a = c end
  end
  return a
end

-- Le contenu : pour chaque case du reste de l'arbre res (sauf les objets du projet eux-mêmes, déjà faits), la part « sacs »
-- que le calcul prend (have[1] : jamais la pile entière, une ligne incomplète part avec ce qu'il y a), plus un exemplaire
-- du patron de chaque recette du projet présent dans les sacs. emplacements = { { sac, emplacement, id, count }, … } (les
-- sacs, ns.emplacementsDesSacs). Une pièce jointe = une pile d'un emplacement : { sac, emplacement, id, n, pile (ce que
-- l'emplacement contient : n < pile, la pile est à couper) } ; une quantité qui dépasse une pile en prend plusieurs.
-- Rend les lettres, de 12 pièces au plus : { { pièce, … }, … }.
-- ponytail: le patron d'un enchantement sans case (racine sans objet) n'est pas joint.
function ns.contenuLettre(res, emplacements)
  local veut, ordre = {}, {}
  local function ajouter(id, n)
    if n > 0 and not veut[id] then veut[id], ordre[#ordre + 1] = n, id end
  end
  for _, n in ipairs(res.cases) do
    if n.kind ~= "target" then ajouter(n.id, n.have[1]) end
  end
  for _, n in ipairs(res.cases) do
    local patron = n.made > 0 and n.recipe and (n.recipe.patron or ns.recipeItem(n.recipe.name or ""))
    if patron then ajouter(patron, 1) end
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
  return lettres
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

-- Pose une lettre dans la lettre du jeu, boîte aux lettres ouverte : l'onglet d'envoi, « À : » (modifiable ensuite), le
-- sujet, puis les pièces une par une (la pile au curseur, coupée s'il le faut, posée dans un emplacement libre de pièce
-- jointe). N'envoie jamais : le joueur clique Envoyer. Finie : fin(pièces non jointes, raison ou nil). Jamais d'erreur Lua :
-- un appel du jeu absent ou qui plante compte la pièce comme non jointe, et le curseur est vidé.
-- ponytail: rien de ceci n'est vérifié sur Forever (le source de sa boîte aux lettres n'est pas dans l'atelier), à voir en jeu :
--   * MailFrameTab_OnClick(nil, 2) ouvre l'onglet « Envoyer un message » ;
--   * SendMailNameEditBox / SendMailSubjectEditBox : les champs « À : » et « Objet : » ; le prénom seul désigne mon personnage ;
--   * C_Container.SplitContainerItem(sac, emplacement, n) met n objets au curseur tout de suite, et
--     ClickSendMailItemButton(i) accepte une pile coupée (sinon : la couper d'abord vers un emplacement vide) ;
--   * C_Container.PickupContainerItem + ClickSendMailItemButton(i) hors d'un clic matériel (ici, le PostClick du bouton) ;
--   * GetSendMailItem(i) rend nil pour un emplacement de pièce jointe vide, CursorHasItem() dit un curseur plein ;
--   * 0,3 s entre deux pièces suffit au verrou de l'objet ; sinon attendre MAIL_SEND_INFO_UPDATE ou ITEM_LOCK_CHANGED.
function ns.poserLettre(prenom, sujet, pieces, fin)
  local C = C_Container
  if not (SendMailNameEditBox and SendMailSubjectEditBox and ClickSendMailItemButton and ClearCursor
    and C and C.PickupContainerItem and C.SplitContainerItem) then
    return fin(#pieces, "Lettre du jeu introuvable")
  end
  if MailFrameTab_OnClick then pcall(MailFrameTab_OnClick, nil, 2) end
  if MailFrame and MailFrame.Raise then MailFrame:Raise() end -- la lettre passe devant (skill ui-addon)
  SendMailNameEditBox:SetText(prenom)
  SendMailSubjectEditBox:SetText(sujet)
  local libres = {}
  for i = 1, ATTACHMENTS_MAX_SEND or PIECES do
    if not (GetSendMailItem and GetSendMailItem(i)) then libres[#libres + 1] = i end
  end
  if #libres == 0 then return fin(#pieces, "Lettre pleine : clique Envoyer") end
  local rates = 0
  local function poser(k)
    local piece, i = pieces[k], libres[k]
    if not piece then return fin(rates) end
    if not i then return fin(rates + #pieces - k + 1) end
    ClearCursor()
    local ok = pcall(function()
      if piece.n < piece.pile then C.SplitContainerItem(piece.sac, piece.emplacement, piece.n)
      else C.PickupContainerItem(piece.sac, piece.emplacement) end
      ClickSendMailItemButton(i)
    end)
    C_Timer.After(0.3, function()
      if not ok or (CursorHasItem and CursorHasItem()) or (GetSendMailItem and not GetSendMailItem(i)) then
        rates = rates + 1
        ClearCursor()
      end
      poser(k + 1)
    end)
  end
  poser(1)
end
