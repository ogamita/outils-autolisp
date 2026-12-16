// Datum.cs --- Valeurs AutoLISP « natives » vues du côté C#.
//
// Un Datum est immuable. Son égalité est celle de EQUAL d'AutoLISP, avec
// les types distincts (l'entier 1 et le réel 1.0 sont deux clés différentes,
// comme dans autolisp-hash-table).
using System;
using System.Collections.Generic;

namespace CsHashTable
{
    public enum Kind { Nil, T, Int, Real, Str, Sym, Ename, List, Box }

    public sealed class Datum : IEquatable<Datum>
    {
        public readonly Kind Kind;
        public readonly long Int;        // Int, Ename (identité numérique de l'entité)
        public readonly double Real;     // Real
        public readonly string Str;      // Str, Sym (en majuscules), Box (nom du symbole)
        public readonly Datum[] Items;   // List
        private readonly int hash;

        private Datum(Kind kind, long i, double r, string s, Datum[] items)
        {
            Kind = kind; Int = i; Real = r; Str = s; Items = items;
            hash = ComputeHash();
        }

        public static readonly Datum Nil = new Datum(Kind.Nil, 0, 0, null, null);
        public static readonly Datum T = new Datum(Kind.T, 0, 0, null, null);

        public static Datum OfInt(long i) { return new Datum(Kind.Int, i, 0, null, null); }
        public static Datum OfReal(double r) { return new Datum(Kind.Real, 0, r, null, null); }
        public static Datum OfStr(string s) { return new Datum(Kind.Str, 0, 0, s, null); }
        // AutoLISP ne distingue pas la casse des symboles.
        public static Datum OfSym(string s) { return new Datum(Kind.Sym, 0, 0, s.ToUpperInvariant(), null); }
        public static Datum OfEname(long id) { return new Datum(Kind.Ename, id, 0, null, null); }
        public static Datum OfList(Datum[] items)
        {
            return items.Length == 0 ? Nil : new Datum(Kind.List, 0, 0, null, items);
        }
        // Valeur « boîte » : la vraie valeur vit dans le symbole de ce nom, côté Lisp.
        public static Datum OfBox(string symbol) { return new Datum(Kind.Box, 0, 0, symbol, null); }

        private int ComputeHash()
        {
            unchecked
            {
                int h = (int)Kind * 7919;
                switch (Kind)
                {
                    case Kind.Int: case Kind.Ename: h = h * 31 + Int.GetHashCode(); break;
                    case Kind.Real: h = h * 31 + (Real == 0.0 ? 0 : Real.GetHashCode()); break;
                    case Kind.Str: case Kind.Sym: case Kind.Box:
                        h = h * 31 + StringComparer.Ordinal.GetHashCode(Str); break;
                    case Kind.List:
                        foreach (var d in Items) h = h * 31 + d.hash;
                        break;
                }
                return h;
            }
        }

        public bool Equals(Datum o)
        {
            if (ReferenceEquals(this, o)) return true;
            if (o == null || o.Kind != Kind || o.hash != hash) return false;
            switch (Kind)
            {
                case Kind.Nil: case Kind.T: return true;
                case Kind.Int: case Kind.Ename: return Int == o.Int;
                case Kind.Real: return Real == o.Real;
                case Kind.Str: case Kind.Sym: case Kind.Box:
                    return string.Equals(Str, o.Str, StringComparison.Ordinal);
                case Kind.List:
                    if (Items.Length != o.Items.Length) return false;
                    for (int i = 0; i < Items.Length; i++)
                        if (!Items[i].Equals(o.Items[i])) return false;
                    return true;
            }
            return false;
        }

        public override bool Equals(object obj) { return Equals(obj as Datum); }
        public override int GetHashCode() { return hash; }

        public override string ToString()
        {
            switch (Kind)
            {
                case Kind.Nil: return "nil";
                case Kind.T: return "T";
                case Kind.Int: return Int.ToString();
                case Kind.Ename: return "<Entity name: " + Int.ToString("x") + ">";
                case Kind.Real: return Real.ToString("R", System.Globalization.CultureInfo.InvariantCulture);
                case Kind.Str: return "\"" + Str + "\"";
                case Kind.Sym: return Str;
                case Kind.Box: return "#<box " + Str + ">";
                default: return "(" + string.Join(" ", Array.ConvertAll(Items, x => x.ToString())) + ")";
            }
        }
    }
}
