// Bridge.cs --- Fonctions Lisp (LispFunction) exposées par la DLL.
//
// Ce sont des PRIMITIVES : l'API publique ch-* est écrite en AutoLISP
// (src/lisp/csharp-hash-table.lsp) et appelle ces fonctions ch--*.
// Chaque primitive rend une liste (STATUT ...) : 1 = ok, 0 = absent,
// -1 = erreur (le second élément est alors le message).
//
// Compilé deux fois : -p:Cad=acad (Autodesk.AutoCAD.*) ou Cad=bricscad (Teigha.*).
using System;
using System.Collections.Generic;
using Exception = System.Exception;
#if BRICSCAD
using Teigha.DatabaseServices;
using Bricscad.Runtime;
using Teigha.Runtime;
#else
using Autodesk.AutoCAD.DatabaseServices;
using Autodesk.AutoCAD.Runtime;
#endif

namespace CsHashTable
{
    public static class Bridge
    {

        // ---- ResultBuffer -> Datum -------------------------------------
        private static Datum ParseAtom(TypedValue tv)
        {
            switch ((LispDataType)tv.TypeCode)
            {
                case LispDataType.Nil: return Datum.Nil;
                case LispDataType.T_atom: return Datum.T;
                case LispDataType.Int16: return Datum.OfInt((short)tv.Value);
                case LispDataType.Int32: return Datum.OfInt((int)tv.Value);
                case LispDataType.Double: return Datum.OfReal((double)tv.Value);
                case LispDataType.Text: return Datum.OfStr((string)tv.Value);
                case LispDataType.ObjectId:
                    return Datum.OfEname(((ObjectId)tv.Value).OldIdPtr.ToInt64());
                default:
                    throw new ArgumentException("type de donnée non supporté : " + (LispDataType)tv.TypeCode);
            }
        }

        // Analyse un datum à partir de a[i] (une liste imbriquée est admise).
        private static Datum Parse(TypedValue[] a, ref int i)
        {
            var code = (LispDataType)a[i].TypeCode;
            if (code == LispDataType.ListBegin)
            {
                if (IsTagged(a, i))
                {
                    var tagged = a[i + 2].Value.Equals((short)1) ? Datum.OfBox((string)a[i + 3].Value)
                                                                 : Datum.OfSym((string)a[i + 3].Value);
                    i += 5;
                    return tagged;
                }
                i++;
                var items = new List<Datum>();
                while ((LispDataType)a[i].TypeCode != LispDataType.ListEnd)
                {
                    if ((LispDataType)a[i].TypeCode == LispDataType.DottedPair)
                        throw new ArgumentException("paire pointée non supportée");
                    items.Add(Parse(a, ref i));
                }
                i++; // ListEnd
                return Datum.OfList(items.ToArray());
            }
            var d = ParseAtom(a[i]);
            i++;
            return d;
        }

        // Symbole = (SENTINELLE 0 "NOM"), boîte = (SENTINELLE 1 "NOM") : AutoCAD refuse les
        // symboles comme arguments d'une LispFunction et déforme les paires pointées.
        private const int Tag = -559038737; // sentinelle 0xDEADBEEF

        private static bool IsTagged(TypedValue[] a, int i)
        {
            return i + 4 < a.Length
                && (LispDataType)a[i + 1].TypeCode == LispDataType.Int32
                && (int)a[i + 1].Value == Tag
                && (LispDataType)a[i + 2].TypeCode == LispDataType.Int16
                && (LispDataType)a[i + 3].TypeCode == LispDataType.Text
                && (LispDataType)a[i + 4].TypeCode == LispDataType.ListEnd;
        }

        // Valeur : atome natif, symbole ou boîte ; une liste brute est refusée.
        private static Datum ParseValue(TypedValue[] a, ref int i)
        {
            if ((LispDataType)a[i].TypeCode == LispDataType.ListBegin && !IsTagged(a, i))
                throw new ArgumentException("valeur liste non encapsulée (le Lisp doit la mettre en boîte)");
            return Parse(a, ref i);
        }

        // ---- Datum -> ResultBuffer -------------------------------------
        private static void EmitTagged(List<TypedValue> o, short tag, string name)
        {
            o.Add(new TypedValue((int)LispDataType.ListBegin));
            o.Add(new TypedValue((int)LispDataType.Int32, Tag));
            o.Add(new TypedValue((int)LispDataType.Int16, tag));
            o.Add(new TypedValue((int)LispDataType.Text, name));
            o.Add(new TypedValue((int)LispDataType.ListEnd));
        }

        private static void Emit(List<TypedValue> o, Datum d)
        {
            switch (d.Kind)
            {
                case Kind.Nil: o.Add(new TypedValue((int)LispDataType.Nil)); break;
                case Kind.T: o.Add(new TypedValue((int)LispDataType.T_atom, true)); break;
                case Kind.Int:
                    if (d.Int < int.MinValue || d.Int > int.MaxValue)
                        o.Add(new TypedValue((int)LispDataType.Double, (double)d.Int));
                    else o.Add(new TypedValue((int)LispDataType.Int32, (int)d.Int));
                    break;
                case Kind.Real: o.Add(new TypedValue((int)LispDataType.Double, d.Real)); break;
                case Kind.Str: o.Add(new TypedValue((int)LispDataType.Text, d.Str)); break;
                case Kind.Sym: EmitTagged(o, 0, d.Str); break;
                case Kind.Ename:
                    o.Add(new TypedValue((int)LispDataType.ObjectId, new ObjectId(new IntPtr(d.Int))));
                    break;
                case Kind.Box: EmitTagged(o, 1, d.Str); break;
                case Kind.List:
                    o.Add(new TypedValue((int)LispDataType.ListBegin));
                    foreach (var x in d.Items) Emit(o, x);
                    o.Add(new TypedValue((int)LispDataType.ListEnd));
                    break;
            }
        }

        private static ResultBuffer Reply(int status, params Datum[] data)
        {
            var o = new List<TypedValue>();
            o.Add(new TypedValue((int)LispDataType.ListBegin));
            o.Add(new TypedValue((int)LispDataType.Int16, (short)status));
            foreach (var d in data) Emit(o, d);
            o.Add(new TypedValue((int)LispDataType.ListEnd));
            return new ResultBuffer(o.ToArray());
        }

        private static ResultBuffer Error(Exception e)
        {
            var o = new List<TypedValue>();
            o.Add(new TypedValue((int)LispDataType.ListBegin));
            o.Add(new TypedValue((int)LispDataType.Int16, (short)-1));
            o.Add(new TypedValue((int)LispDataType.Text, e.Message));
            o.Add(new TypedValue((int)LispDataType.ListEnd));
            return new ResultBuffer(o.ToArray());
        }

        private static int ParseId(TypedValue[] a, ref int i)
        {
            var d = Parse(a, ref i);
            if (d.Kind != Kind.Int) throw new ArgumentException("identifiant de table attendu");
            return (int)d.Int;
        }

        private static ResultBuffer WithBoxes(List<string> boxes)
        {
            var d = new Datum[boxes.Count];
            for (int k = 0; k < d.Length; k++) d[k] = Datum.OfStr(boxes[k]);
            return Reply(1, d);
        }

        // ---- Primitives -------------------------------------------------
        // (ch--new EQUAL-P) -> (1 ID)
        [LispFunction("ch--new")]
        public static ResultBuffer New(ResultBuffer args)
        {
            try
            {
                var a = args.AsArray(); int i = 0;
                var d = Parse(a, ref i);
                return Reply(1, Datum.OfInt(Registry.Create(d.Kind == Kind.Nil)));
            }
            catch (Exception e) { return Error(e); }
        }

        // (ch--free ID) -> (1 boîte...)
        [LispFunction("ch--free")]
        public static ResultBuffer Free(ResultBuffer args)
        {
            try
            {
                var a = args.AsArray(); int i = 0;
                return WithBoxes(Registry.Free(ParseId(a, ref i)));
            }
            catch (Exception e) { return Error(e); }
        }

        // (ch--count ID) -> (1 N)
        [LispFunction("ch--count")]
        public static ResultBuffer Count(ResultBuffer args)
        {
            try
            {
                var a = args.AsArray(); int i = 0;
                return Reply(1, Datum.OfInt(Registry.Find(ParseId(a, ref i)).Count));
            }
            catch (Exception e) { return Error(e); }
        }

        // (ch--get ID CLÉ) -> (1 VALEUR) | (0)
        [LispFunction("ch--get")]
        public static ResultBuffer Get(ResultBuffer args)
        {
            try
            {
                var a = args.AsArray(); int i = 0;
                var t = Registry.Find(ParseId(a, ref i));
                var v = t.Get(Parse(a, ref i));
                return v == null ? Reply(0) : Reply(1, v);
            }
            catch (Exception e) { return Error(e); }
        }

        // (ch--put ID CLÉ VALEUR) -> (1 ANCIENNE) | (0) si la clé est nouvelle
        [LispFunction("ch--put")]
        public static ResultBuffer Put(ResultBuffer args)
        {
            try
            {
                var a = args.AsArray(); int i = 0;
                var t = Registry.Find(ParseId(a, ref i));
                var k = Parse(a, ref i);
                var v = ParseValue(a, ref i);
                var old = t.Put(k, v);
                return old == null ? Reply(0) : Reply(1, old);
            }
            catch (Exception e) { return Error(e); }
        }

        // (ch--rem ID CLÉ) -> (1 ANCIENNE) | (0)
        [LispFunction("ch--rem")]
        public static ResultBuffer Rem(ResultBuffer args)
        {
            try
            {
                var a = args.AsArray(); int i = 0;
                var t = Registry.Find(ParseId(a, ref i));
                var old = t.Remove(Parse(a, ref i));
                return old == null ? Reply(0) : Reply(1, old);
            }
            catch (Exception e) { return Error(e); }
        }

        // (ch--clr ID) -> (1 boîte...) : symboles de boîtes que le Lisp doit délier
        [LispFunction("ch--clr")]
        public static ResultBuffer Clr(ResultBuffer args)
        {
            try
            {
                var a = args.AsArray(); int i = 0;
                return WithBoxes(Registry.Find(ParseId(a, ref i)).Clear());
            }
            catch (Exception e) { return Error(e); }
        }

        // (ch--entries ID) -> (1 K1 V1 K2 V2 ...) ; ordre non spécifié
        [LispFunction("ch--entries")]
        public static ResultBuffer Entries(ResultBuffer args)
        {
            try
            {
                var a = args.AsArray(); int i = 0;
                var es = Registry.Find(ParseId(a, ref i)).Entries();
                var o = new List<Datum>(es.Length * 2);
                foreach (var kv in es) { o.Add(kv.Key); o.Add(kv.Value); }
                return Reply(1, o.ToArray());
            }
            catch (Exception e) { return Error(e); }
        }

        // (ch--sxhash CLÉ) -> (1 HASH) entier >= 0
        [LispFunction("ch--sxhash")]
        public static ResultBuffer SxHash(ResultBuffer args)
        {
            try
            {
                var a = args.AsArray(); int i = 0;
                return Reply(1, Datum.OfInt(Parse(a, ref i).GetHashCode() & 0x7fffffff));
            }
            catch (Exception e) { return Error(e); }
        }

        // (ch--version) -> (1 "x.y.z")
        [LispFunction("ch--version")]
        public static ResultBuffer Version(ResultBuffer args)
        {
            return Reply(1, Datum.OfStr(typeof(Bridge).Assembly.GetName().Version.ToString()));
        }

        // (ch--describe ARG...) -> "code:valeur ..." : diagnostic des types reçus.
        [LispFunction("ch--describe")]
        public static ResultBuffer Describe(ResultBuffer args)
        {
            var sb = new System.Text.StringBuilder();
            foreach (var tv in args.AsArray())
                sb.Append(tv.TypeCode).Append(':').Append(tv.Value).Append(' ');
            return new ResultBuffer(new TypedValue((int)LispDataType.Text, sb.ToString()));
        }
    }
}
