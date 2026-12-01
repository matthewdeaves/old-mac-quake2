#!/bin/sh
# macho-archs.sh - print a Mach-O file's slices as `lipo -archs` would
# ("ppc750 ppc7400 i386 x86_64 arm64"), read from the header bytes because
# current lipo cannot name PowerPC subtypes (ADR 0002). Plain sh + od (hexdump on Panther): runs on
# the workstation, Linux and a Tiger host alike. An unrecognised cputype/subtype
# prints as "cpu<type>/<subtype>", never a guess.
#
# usage: scripts/macho-archs.sh FILE      exit 1 if FILE is unreadable or not Mach-O

f="${1:?usage: $0 FILE}"
[ -r "$f" ] || { echo "macho-archs: cannot read $f" >&2; exit 1; }

# N bytes at offset: od where it takes -t/-j/-N (Linux, Tiger and later, current macOS); Panther's od is
# hexdump(1)'s compat shim and rejects all three, so fall back to hexdump -v (-v: no '*' line folding).
# Linux images may lack hexdump, which is why od stays first. $1 offset, $2 count, $3 u1|x1.
rd () {
	if [ "$3" = x1 ]; then od -An -tx1 -j "$1" -N "$2" "$f" 2>/dev/null || hexdump -v -s "$1" -n "$2" -e '1/1 "%02x "' "$f"
	else od -An -tu1 -j "$1" -N "$2" "$f" 2>/dev/null || hexdump -v -s "$1" -n "$2" -e '1/1 "%u "' "$f"; fi
}

# u32 at byte offset $1, big-endian ($2=be) or little-endian ($2=le), as decimal.
u32 () {
	bytes=$(rd "$1" 4 u1)
	b1="" b2="" b3="" b4="" extra=""
	read -r b1 b2 b3 b4 extra <<-END
	$bytes
	END
	[ -n "$b4" ] && [ -z "$extra" ] || { echo 0; return; }
	if [ "$2" = be ]; then
		echo $(( (b1 << 24) | (b2 << 16) | (b3 << 8) | b4 ))
	else
		echo $(( (b4 << 24) | (b3 << 16) | (b2 << 8) | b1 ))
	fi
}

name () {  # cputype cpusubtype (decimal, subtype with capability bits masked)
	case "$1/$2" in
	18/0)          echo ppc ;;       # generic ppc (ALL): a launch blocker on Tiger/Leopard
	18/9)          echo ppc750 ;;
	18/10)         echo ppc7400 ;;
	18/11)         echo ppc7450 ;;
	18/100)        echo ppc970 ;;
	7/3)           echo i386 ;;
	16777223/3)    echo x86_64 ;;
	16777223/8)    echo x86_64h ;;
	16777228/0)    echo arm64 ;;
	16777228/2)    echo arm64e ;;
	*)             echo "cpu$1/$2" ;;
	esac
}

magic=$(rd 0 4 x1 | tr -d ' \n')
case "$magic" in
cafebabe)                                  # fat: header is always big-endian
	n=$(u32 4 be)
	[ "$n" -ge 1 ] && [ "$n" -le 16 ] || { echo "macho-archs: bad fat header in $f" >&2; exit 1; }
	out="" i=0
	while [ "$i" -lt "$n" ]; do
		o=$((8 + i * 20))
		out="$out $(name "$(u32 $o be)" $(( $(u32 $((o + 4)) be) & 16777215 )))"
		i=$((i + 1))
	done
	echo "${out# }"
	;;
feedface|feedfacf)                         # thin, big-endian (PowerPC)
	name "$(u32 4 be)" $(( $(u32 8 be) & 16777215 ))
	;;
cefaedfe|cffaedfe)                         # thin, little-endian (Intel, arm64)
	name "$(u32 4 le)" $(( $(u32 8 le) & 16777215 ))
	;;
*)
	echo "macho-archs: not a Mach-O file: $f (magic $magic)" >&2
	exit 1
	;;
esac
