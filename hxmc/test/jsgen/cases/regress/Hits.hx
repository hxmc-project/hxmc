package regress;

// module-level variables that a function reassigns, in a module the split "regress" and the split nested in it use
// (so they live in regress's file): the nested split's file got copies of their values as it loaded, and kept
// reading those after the function changed them (and could not assign them: they were constants there)
var hit = "none";
var count = 0;

function look(what:String) {
	hit = what;
	count++;
}

function report() return hit + " " + count;
