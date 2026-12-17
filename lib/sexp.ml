type t = { value : value; span : Span.t }
and value = Atom of string | Quoted of string | List of t list
