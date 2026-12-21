abbrev Region := Nat
abbrev Thread := Nat

inductive Loc where
  | obj (home : Option Region)
  | stk (thread : Thread) (segment : Option Region)

structure Run where
  parent : Region → Option Region
  owner : Region → Thread
  ordered : ∀ r p, parent r = some p → p < r

inductive Anc (R : Run) : Region → Region → Prop where
  | self (r) : Anc R r r
  | up {a p r} : R.parent a = some p → Anc R p r → Anc R a r

def Within (R : Run) (o : Option Region) (r : Region) : Prop :=
  ∃ a, o = some a ∧ Anc R a r

structure State where
  current : Thread → Option Region
  opened : Region → Prop
  freed : Region → Prop
  shared : Region → Prop
  reusable : Region → Prop
  holds : Loc → Region → Prop

def start : State where
  current _ := none
  opened _ := False
  freed _ := False
  shared _ := False
  reusable _ := False
  holds _ _ := False

def State.has (s : State) (t : Thread) (r : Region) : Prop :=
  ∃ g, s.holds (.stk t g) r

def State.reaches (s : State) (t : Thread) : Option Region → Prop
  | none => True
  | some a => s.has t a ∧ ¬ s.freed a

def State.write (s : State) (l : Loc) (r : Region) : State :=
  { s with holds := fun l' r' => s.holds l' r' ∨ (l' = l ∧ r' = r) }

def State.share (R : Run) (s : State) (when : Prop) (r : Region) : State :=
  { s with shared := fun a => s.shared a ∨ (when ∧ Anc R r a) }

def leaks (s : State) (t : Thread) (r : Region) : Prop :=
  ∃ g, g ≠ some r ∧ s.holds (.stk t g) r

def State.free (R : Run) (s : State) (t : Thread) (r : Region) : State where
  current t' := if t' = t then R.parent r else s.current t'
  opened := s.opened
  freed a := s.freed a ∨ a = r
  shared a := s.shared a ∨ (leaks s t r ∧ Anc R r a)
  reusable a := s.reusable a ∨ (a = r ∧ ¬ (s.shared r ∨ leaks s t r))
  holds l a := s.holds l a ∧ l ≠ .obj (some r) ∧ l ≠ .stk t (some r)

inductive Step (R : Run) : State → State → Prop where
  | enter (s t r) : ¬ s.opened r → R.parent r = s.current t → R.owner r = t →
      Step R s { s with
        opened := fun a => s.opened a ∨ a = r
        current := fun t' => if t' = t then some r else s.current t' }
  | alloc (s t r g) : s.current t = some r → Step R s (s.write (.stk t g) r)
  | move (s t r g) : s.has t r → Step R s (s.write (.stk t g) r)
  | load (s t o r g) : s.reaches t o → s.holds (.obj o) r →
      Step R s (s.write (.stk t g) r)
  | store (s t o r) : s.reaches t o → s.has t r →
      Step R s ((s.share R (¬ Within R o r) r).write (.obj o) r)
  | storeFresh (s t a r) : s.current t = some a → s.has t r →
      Step R s (s.write (.obj (some a)) r)
  | mark (s r) : Step R s (s.share R True r)
  | free (s t r) : s.current t = some r → Step R s (s.free R t r)
  | collect (s r) : s.freed r → (∀ l, ¬ s.holds l r) →
      Step R s { s with reusable := fun a => s.reusable a ∨ a = r }

inductive Reachable (R : Run) : State → Prop where
  | start : Reachable R start
  | step {s s'} : Reachable R s → Step R s s' → Reachable R s'

structure Sound (R : Run) (s : State) : Prop where
  obj : ∀ o r, s.holds (.obj o) r → s.shared r ∨ Within R o r
  stk : ∀ t g r, s.holds (.stk t g) r → s.shared r ∨ Within R (s.current t) r
  up : ∀ r p, s.shared r → R.parent r = some p → s.shared p
  cur : ∀ t r, s.current t = some r → s.opened r ∧ ¬ s.freed r ∧ R.owner r = t
  chain : ∀ r, s.opened r → ¬ s.freed r → Within R (s.current (R.owner r)) r
  parent : ∀ r p, s.opened r → R.parent r = some p →
    s.opened p ∧ R.owner p = R.owner r ∧ (¬ s.freed r → ¬ s.freed p)
  dead : ∀ r a, s.freed r → ¬ s.holds (.obj (some r)) a
  home : ∀ a r, s.holds (.obj (some a)) r → s.opened a
  held : ∀ l r, s.holds l r → s.opened r
  freed : ∀ r, s.freed r → s.opened r
  reuse : ∀ r, s.reusable r → s.freed r ∧ ∀ l, ¬ s.holds l r

theorem Anc.trans {R a b c} (h : Anc R a b) (k : Anc R b c) : Anc R a c := by
  induction h with
  | self => exact k
  | up e _ ih => exact .up e (ih k)

theorem Anc.le {R a r} (h : Anc R a r) : r ≤ a := by
  induction h with
  | self => exact Nat.le_refl _
  | up e _ ih => exact Nat.le_trans ih (Nat.le_of_lt (R.ordered _ _ e))

theorem Anc.shared {R s a r} (i : Sound R s) (h : Anc R a r) (k : s.shared a) : s.shared r := by
  induction h with
  | self => exact k
  | up e _ ih => exact ih (i.up _ _ k e)

theorem Anc.owner {R s a r} (i : Sound R s) (h : Anc R a r) (k : s.opened a) :
    R.owner r = R.owner a := by
  induction h with
  | self => rfl
  | up e _ ih =>
    have p := i.parent _ _ k e
    exact (ih p.1).trans p.2.1

theorem share_up {R s} (i : Sound R s) (w : Prop) (q r p) :
    (s.shared r ∨ (w ∧ Anc R q r)) → R.parent r = some p → (s.shared p ∨ (w ∧ Anc R q p)) := by
  intro h e
  rcases h with h | ⟨hw, h⟩
  · exact .inl (i.up _ _ h e)
  · exact .inr ⟨hw, h.trans (.up e (.self _))⟩

theorem share_inv {R s} (i : Sound R s) (w r) : Sound R (s.share R w r) where
  obj o a h := (i.obj o a h).imp .inl id
  stk t g a h := (i.stk t g a h).imp .inl id
  up := share_up i w r
  cur := i.cur
  chain := i.chain
  parent := i.parent
  dead := i.dead
  home := i.home
  held := i.held
  freed := i.freed
  reuse := i.reuse

theorem has_inv {R s t r} (i : Sound R s) (h : s.has t r) :
    s.shared r ∨ Within R (s.current t) r :=
  h.elim fun g k => i.stk t g r k

theorem write_stk {R s t g r} (i : Sound R s) (k : s.shared r ∨ Within R (s.current t) r)
    (op : s.opened r) (nr : ¬ s.reusable r) : Sound R (s.write (.stk t g) r) where
  obj o a h := by
    rcases h with h | ⟨h, _⟩
    · exact i.obj o a h
    · cases h
  stk t' g' a h := by
    rcases h with h | ⟨h, e⟩
    · exact i.stk t' g' a h
    · cases h; cases e; exact k
  up := i.up
  cur := i.cur
  chain := i.chain
  parent := i.parent
  dead a b f h := by
    rcases h with h | ⟨h, _⟩
    · exact i.dead a b f h
    · cases h
  home a b h := by
    rcases h with h | ⟨h, _⟩
    · exact i.home a b h
    · cases h
  held l a h := by
    rcases h with h | ⟨_, e⟩
    · exact i.held l a h
    · cases e; exact op
  freed := i.freed
  reuse a u := by
    refine ⟨(i.reuse a u).1, fun l h => ?_⟩
    rcases h with h | ⟨_, e⟩
    · exact (i.reuse a u).2 l h
    · cases e; exact nr u

theorem write_obj {R s o r} (i : Sound R s) (k : s.shared r ∨ Within R o r)
    (live : ∀ a, o = some a → s.opened a ∧ ¬ s.freed a)
    (op : s.opened r) (nr : ¬ s.reusable r) : Sound R (s.write (.obj o) r) where
  obj o' a h := by
    rcases h with h | ⟨h, e⟩
    · exact i.obj o' a h
    · cases h; cases e; exact k
  stk t g a h := by
    rcases h with h | ⟨h, _⟩
    · exact i.stk t g a h
    · cases h
  up := i.up
  cur := i.cur
  chain := i.chain
  parent := i.parent
  dead a b f h := by
    rcases h with h | ⟨h, _⟩
    · exact i.dead a b f h
    · cases h; exact (live a rfl).2 f
  home a b h := by
    rcases h with h | ⟨h, _⟩
    · exact i.home a b h
    · cases h; exact (live a rfl).1
  held l a h := by
    rcases h with h | ⟨_, e⟩
    · exact i.held l a h
    · cases e; exact op
  freed := i.freed
  reuse a u := by
    refine ⟨(i.reuse a u).1, fun l h => ?_⟩
    rcases h with h | ⟨_, e⟩
    · exact (i.reuse a u).2 l h
    · cases e; exact nr u

theorem not_reusable {R s l r} (i : Sound R s) (h : s.holds l r) : ¬ s.reusable r :=
  fun u => (i.reuse r u).2 l h

theorem loaded {R s t o r} (i : Sound R s) (h : s.reaches t o) (k : s.holds (.obj o) r) :
    s.shared r ∨ Within R (s.current t) r := by
  rcases i.obj o r k with j | ⟨a, e, j⟩
  · exact .inl j
  · subst e
    rcases has_inv i h.1 with h | ⟨c, e, h⟩
    · exact .inl (j.shared i h)
    · exact .inr ⟨c, e, h.trans j⟩

theorem enter_inv {R s t r} (i : Sound R s) (new : ¬ s.opened r)
    (pe : R.parent r = s.current t) (ow : R.owner r = t) :
    Sound R { s with
      opened := fun a => s.opened a ∨ a = r
      current := fun t' => if t' = t then some r else s.current t' } := by
  have widen : ∀ t' a, Within R (s.current t') a →
      Within R (if t' = t then some r else s.current t') a := by
    intro t' a ⟨c, e, h⟩
    by_cases q : t' = t
    · subst q; simp only [ite_true]; exact ⟨r, rfl, .up (pe.trans e) h⟩
    · simp only [ite_eq_right q]; exact ⟨c, e, h⟩
  constructor
  · exact i.obj
  · exact fun t' g a h => (i.stk t' g a h).imp id (widen t' a)
  · exact i.up
  · intro t' a e
    by_cases q : t' = t
    · subst q; simp only [ite_true] at e; cases e
      exact ⟨.inr rfl, fun f => new (i.freed _ f), ow⟩
    · simp only [ite_eq_right q] at e
      have c := i.cur t' a e
      exact ⟨.inl c.1, c.2⟩
  · intro a h f
    rcases h with h | h
    · exact widen _ a (i.chain a h f)
    · subst h; simp only [ow, ite_true]; exact ⟨a, rfl, .self a⟩
  · intro a p h e
    rcases h with h | h
    · have q := i.parent a p h e
      exact ⟨.inl q.1, q.2⟩
    · subst h
      have c := i.cur t p (pe.symm.trans e)
      exact ⟨.inl c.1, c.2.2.trans ow.symm, fun _ => c.2.1⟩
  · exact i.dead
  · exact fun a b h => .inl (i.home a b h)
  · exact fun l a h => .inl (i.held l a h)
  · exact fun a h => .inl (i.freed a h)
  · exact i.reuse

theorem innermost {R s t r a} (i : Sound R s) (c : s.current t = some r)
    (o : s.opened a) (f : ¬ s.freed a) (h : Anc R a r) : a = r := by
  have ow : R.owner a = t := (h.owner i o).symm.trans (i.cur t r c).2.2
  rcases i.chain a o f with ⟨b, e, k⟩
  rw [ow, c] at e; cases e
  exact Nat.le_antisymm k.le h.le

theorem outside {R r a} (h : Anc R r a) (n : a ≠ r) : Within R (R.parent r) a := by
  cases h with
  | self => exact absurd rfl n
  | up e k => exact ⟨_, e, k⟩

theorem free_inv {R s t r} (i : Sound R s) (c : s.current t = some r) :
    Sound R (s.free R t r) := by
  have cr := i.cur t r c
  constructor
  · exact fun o a h => (i.obj o a h.1).imp .inl id
  · intro t' g a h
    by_cases q : t' = t
    · subst q
      by_cases e : a = r
      · subst e
        exact .inl (.inr ⟨⟨g, fun e => h.2.2 (by rw [e]), h.1⟩, .self a⟩)
      · rcases i.stk t' g a h.1 with k | ⟨b, eb, k⟩
        · exact .inl (.inl k)
        · rw [c] at eb; cases eb
          refine .inr ?_
          simp only [State.free, ite_true]
          exact outside k e
    · refine (i.stk t' g a h.1).imp .inl fun k => ?_
      simp only [State.free, ite_eq_right q]; exact k
  · exact share_up i (leaks s t r) r
  · intro t' a e
    by_cases q : t' = t
    · subst q; simp only [State.free, ite_true] at e
      have p := i.parent r a cr.1 e
      refine ⟨p.1, fun f => ?_, p.2.1.trans cr.2.2⟩
      rcases f with f | f
      · exact p.2.2 cr.2.1 f
      · exact Nat.lt_irrefl _ (f ▸ R.ordered r a e)
    · simp only [State.free, ite_eq_right q] at e
      have k := i.cur t' a e
      refine ⟨k.1, fun f => ?_, k.2.2⟩
      rcases f with f | f
      · exact k.2.1 f
      · subst f; exact q (k.2.2.symm.trans cr.2.2)
  · intro a o f
    have fa : ¬ s.freed a := fun h => f (.inl h)
    have na : a ≠ r := fun h => f (.inr h)
    have k := i.chain a o fa
    by_cases q : R.owner a = t
    · simp only [State.free, ite_eq_left q]
      rw [q, c] at k
      rcases k with ⟨b, e, k⟩; cases e
      exact outside k na
    · simp only [State.free, ite_eq_right q]; exact k
  · intro a p o e
    have q := i.parent a p o e
    refine ⟨q.1, q.2.1, fun f g => ?_⟩
    have fa : ¬ s.freed a := fun h => f (.inl h)
    rcases g with g | g
    · exact q.2.2 fa g
    · subst g
      exact f (.inr (innermost i c o fa (.up e (.self p))))
  · intro a b f h
    rcases f with f | f
    · exact i.dead a b f h.1
    · subst f; exact h.2.1 rfl
  · exact fun a b h => i.home a b h.1
  · exact fun l a h => i.held l a h.1
  · intro a f
    rcases f with f | f
    · exact i.freed a f
    · subst f; exact cr.1
  · intro a u
    rcases u with u | ⟨e, u⟩
    · exact ⟨.inl (i.reuse a u).1, fun l h => (i.reuse a u).2 l h.1⟩
    · subst e
      refine ⟨.inr rfl, fun l h => ?_⟩
      cases l with
      | obj o =>
        rcases i.obj o a h.1 with k | ⟨b, e, k⟩
        · exact u (.inl k)
        · subst e
          have ob := i.home b a h.1
          have fb : ¬ s.freed b := fun f => i.dead b a f h.1
          exact h.2.1 (by rw [innermost i c ob fb k])
      | stk t' g =>
        rcases i.stk t' g a h.1 with k | ⟨b, e, k⟩
        · exact u (.inl k)
        · have cb := i.cur t' b e
          have same : t' = t := cb.2.2.symm.trans ((k.owner i cb.1).symm.trans cr.2.2)
          subst same
          exact u (.inr ⟨g, fun e => h.2.2 (by rw [e]), h.1⟩)

theorem step_inv {R s s'} (i : Sound R s) (h : Step R s s') : Sound R s' := by
  cases h with
  | enter t r new pe ow => exact enter_inv i new pe ow
  | alloc t r g c =>
    have k := i.cur t r c
    exact write_stk i (.inr ⟨r, c, .self r⟩) k.1 fun u => k.2.1 (i.reuse r u).1
  | move t r g h =>
    rcases h with ⟨g', h⟩
    exact write_stk i (i.stk t g' r h) (i.held _ r h) (not_reusable i h)
  | load t o r g h k =>
    exact write_stk i (loaded i h k) (i.held _ r k) (not_reusable i k)
  | store t o r h k =>
    rcases k with ⟨g, k⟩
    refine write_obj (share_inv i _ r) ?_ ?_ (i.held _ r k) (i.reuse r · |>.2 _ k)
    · by_cases w : Within R o r
      · exact .inr w
      · exact .inl (.inr ⟨w, .self r⟩)
    · intro a e; subst e
      exact ⟨h.1.elim fun _ q => i.held _ a q, h.2⟩
  | storeFresh t a r c k =>
    have q := i.cur t a c
    refine write_obj i (c ▸ has_inv i k) ?_ ?_ ?_
    · intro b e; cases e; exact ⟨q.1, q.2.1⟩
    · exact k.elim fun _ k => i.held _ r k
    · exact k.elim fun _ k => not_reusable i k
  | mark r => exact share_inv i True r
  | free t r c => exact free_inv i c
  | collect r f n =>
    refine { i with reuse := ?_ }
    intro a u
    rcases u with u | u
    · exact i.reuse a u
    · subst u; exact ⟨f, n⟩

theorem start_inv (R : Run) : Sound R start := by
  constructor <;> intros <;> simp_all [start]

theorem reachable_inv {R s} (h : Reachable R s) : Sound R s := by
  induction h with
  | start => exact start_inv R
  | step _ k i => exact step_inv i k

/-- Memory that a later region can take has no pointer into it. -/
theorem no_reuse_while_held {R s r} (h : Reachable R s) (u : s.reusable r) (l : Loc) :
    ¬ s.holds l r :=
  ((reachable_inv h).reuse r u).2 l

/-- A pointer that a thread holds leads to a live region or to a freed one whose memory faults. -/
theorem read_is_live_or_faults {R s t r} (h : Reachable R s) (k : s.has t r) :
    ¬ s.freed r ∨ (s.freed r ∧ ¬ s.reusable r) := by
  rcases k with ⟨g, k⟩
  by_cases f : s.freed r
  · exact .inr ⟨f, fun u => no_reuse_while_held h u _ k⟩
  · exact .inl f

def fresh_in_heap (s : State) (r : Region) : State := s.write (.obj none) r

/-- Skipping the barrier for a new object is wrong when the object is on the heap. -/
theorem heap_store_needs_barrier :
    ∃ (R : Run) (s : State), Reachable R s ∧ s.has 0 0 ∧
      ∃ l, ((fresh_in_heap s 0).free R 0 0).reusable 0 ∧
        ((fresh_in_heap s 0).free R 0 0).holds l 0 := by
  let R : Run := { parent := fun _ => none, owner := fun _ => 0, ordered := by intro _ _ h; cases h }
  let s1 : State := { start with
    opened := fun a => start.opened a ∨ a = 0
    current := fun t' => if t' = 0 then some 0 else start.current t' }
  have r1 : Reachable R s1 := .step .start (.enter start 0 0 (fun h => h) rfl rfl)
  have r2 : Reachable R (s1.write (.stk 0 (some 0)) 0) := .step r1 (.alloc s1 0 0 (some 0) rfl)
  refine ⟨R, _, r2, ⟨some 0, .inr ⟨rfl, rfl⟩⟩, .obj none, .inr ⟨rfl, ?_⟩, .inr ⟨rfl, rfl⟩, ?_, ?_⟩
  · rintro (h | ⟨g, n, h⟩)
    · exact h
    · rcases h with (h | ⟨h, _⟩) | ⟨h, _⟩
      · exact h
      · cases h; exact n rfl
      · cases h
  · intro h; cases h
  · intro h; cases h

#print axioms no_reuse_while_held
#print axioms read_is_live_or_faults
#print axioms heap_store_needs_barrier
