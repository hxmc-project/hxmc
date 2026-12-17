package regress;

// functions of a module only the nested split uses, so they are in its file (not in its initializer), that read and
// write regress.Hits' variables
function surfaceAt(what:String) {
	regress.Hits.look(what);
	return regress.Hits.hit + " " + regress.Hits.count;
}

function bump() regress.Hits.count += 100;
