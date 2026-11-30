class_name InteractionManager extends Node

@export var sign : Signature
@export var brief : BriefcaseMachine
@export var heaven : Heaven
@export var intro : IntroManager
@export var cursor : CursorManager
@export var mouseRay : MouseRaycast
@export var shotgun : ShotgunShooting
@export var decision : DecisionTextManager
@export var itemManager : ItemManager
@export var itemInteraction : ItemInteraction
@export var crt : CRT
var activeParent
var activeInteractionBranch
var checking = true
var pending_tap = false
var tap_start_msec := 0
var tap_branch = null
var long_press_msec := 450

func _process(delta):
	CheckPickupLerp()
	CheckInteractionBranch()
	if (checking): CheckIfHovering()
	pass

func _input(event):
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			pending_tap = true
			tap_start_msec = Time.get_ticks_msec()
			tap_branch = activeInteractionBranch
		elif (pending_tap):
			pending_tap = false
			var held_msec := Time.get_ticks_msec() - tap_start_msec
			if (held_msec >= long_press_msec):
				CancelSelection()
			else:
				ExecuteBranch(tap_branch)
			tap_branch = null

func ExecuteBranch(br):
	if (br == null): return
	if (!br.interactionAllowed || br.interactionInvalid): return
	var childArray = br.get_parent().get_children()
	for i in range(childArray.size()): if (childArray[i] is PickupIndicator): childArray[i].SnapToMax()
	if (!br.isGrid): InteractWith(br.interactionAlias)
	else: InteractWithGrid(br.gridIndex)

func MainInteractionEvent():
	ExecuteBranch(activeInteractionBranch)

func CancelSelection():
	mouseRay.mouse = Vector2(-1000, -1000)
	mouseRay.get_selection()
	activeParent = null
	activeInteractionBranch = null
	CheckPickupLerp()
	CheckInteractionBranch()
	cursor.SetCursorImage("point")

func CheckIfHovering():
	if (activeInteractionBranch != null && activeInteractionBranch.interactionAllowed):
		if (activeInteractionBranch.interactionAllowed && !activeInteractionBranch.interactionInvalid):
			cursor.SetCursorImage("hover")
		else: if (activeInteractionBranch.interactionAllowed && activeInteractionBranch.interactionInvalid):
			cursor.SetCursorImage("invalid")
	else:
		cursor.SetCursorImage("point")

func InteractWith(alias : String):
	match(alias):
		"shotgun":
			shotgun.GrabShotgun()
		"text dealer":
			shotgun.Shoot("dealer")
			decision.SetUI(false)
		"text you":
			shotgun.Shoot("self")
			decision.SetUI(false)
		"briefcase intake":
			itemManager.GrabItem()
		"item":
			if (activeInteractionBranch.itemName != ""):
				itemInteraction.PickupItemFromTable(activeInteractionBranch.get_parent(), activeInteractionBranch.itemName)
		"bathroom door":
			intro.Interaction_BathroomDoor()
		"backroom door":
			intro.Interaction_BackroomDoor()
		"heaven door":
			heaven.Fly()
		"latch left":
			brief.OpenLatch("L")
		"latch right":
			brief.OpenLatch("R")
		"briefcase lid":
			brief.OpenLid()
		"release form on table":
			sign.PickUpWaiver()
		"signature machine button":
			sign.GetInput(activeInteractionBranch.signatureButton_letterAlias, activeInteractionBranch.signatureButton_specialAlias)
			activeInteractionBranch.assignedSignatureButton.Press()
		"pill bottle":
			intro.Interaction_PillBottle()
		"pill choice no":
			intro.SelectedPill(false)
		"pill choice yes":
			intro.SelectedPill(true)
		"double yes":
			shotgun.roundManager.Response(true)
		"double no":
			shotgun.roundManager.Response(false)
		"crt":
			intro.Interaction_CRT()
		"crt button":
			if (activeInteractionBranch.crtButton_alias != ""): 
				#activeInteractionBranch.get_parent().get_child(1).Press()
				crt.Interaction(activeInteractionBranch.crtButton_alias)

func SignatureButtonRemote(assignedBranch : SignButton, alias : String):
	sign.GetInput(alias, alias)
	assignedBranch.Press()
	pass

func InteractWithGrid(tempGridIndex : int):
	itemManager.PlaceDownItem(tempGridIndex)
	pass

func CheckPickupLerp():
	if (mouseRay.result != null && mouseRay.result.has("collider") && cursor.cursor_visible):
		var parent = mouseRay.result.collider.get_parent()
		activeParent = parent
		var childArray = parent.get_children()
		for i in range(childArray.size()):
			if (childArray[i] is PickupIndicator):
				var indicator = childArray[i]
		pass
	else:	
		activeParent = null
	pass

func CheckInteractionBranch():
	var isFound = null
	if (activeParent != null):
		var childArray = activeParent.get_children()
		for i in range(childArray.size()):
			if (childArray[i] is InteractionBranch):
				var branch = childArray[i]
				# activeInteractionBranch = childArray[i]
				isFound = childArray[i]
				break
	if (isFound):
		activeInteractionBranch = isFound
	else:
		activeInteractionBranch = null
