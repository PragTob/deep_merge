defmodule DeepMergeTest do
  use ExUnit.Case
  doctest DeepMerge
  import DeepMerge

  # Elixir 1.20 introduced stricter type checking that emits warnings when
  # intentionally incompatible types are passed, so we skip those tests there.
  # Errors are omitted on compilation already, so we need to never compile them.
  @skip_incompatible_type_tests Version.match?(System.version(), ">= 1.20.0")

  test "with different keyword list & list combinations" do
    assert deep_merge([a: [b: []], f: 5], a: [b: [c: 2]]) == [f: 5, a: [b: [c: 2]]]

    assert deep_merge([a: [b: [c: 2]], f: 5], a: [b: []]) == [f: 5, a: [b: [c: 2]]]

    assert deep_merge([a: [b: [c: 2]], f: 5], a: [b: [1, 2, 3]]) == [f: 5, a: [b: [1, 2, 3]]]

    assert deep_merge([a: [b: [1, 2, 3]], f: 5], a: [b: [c: 2]]) == [f: 5, a: [b: [c: 2]]]

    assert deep_merge([a: [b: []], f: 5], a: [b: []]) == [f: 5, a: [b: []]]
  end

  test "with lists that start with a pair but aren't keyword lists" do
    assert deep_merge(%{a: [{Foo, []}, Bar]}, %{a: [{Baz, []}]}) == %{a: [{Baz, []}]}
    assert deep_merge(%{a: [{Baz, []}]}, %{a: [{Foo, []}, Bar]}) == %{a: [{Foo, []}, Bar]}
    assert deep_merge(%{a: [{"b", 1}]}, %{a: [{"c", 2}]}) == %{a: [{"c", 2}]}
  end

  defmodule User do
    defstruct [:attrs]
  end

  describe ".deep_merge/2" do
    test "doesn't attempt to merge structs" do
      original = %{a: %User{attrs: %{b: 1}}}
      override = %{a: %User{attrs: %{c: 2}}}
      assert deep_merge(original, override) == override
    end

    test "merges Structs with the Resolver protocol implemented" do
      original = %{a: %MyStruct{attrs: %{b: 1}}}
      override = %{a: %MyStruct{attrs: %{c: 2}}}

      assert deep_merge(original, override) == %{a: %MyStruct{attrs: %{b: 1, c: 2}}}
    end

    test "merges Structs with protocol implemented even in the top level" do
      original = %MyStruct{attrs: %{b: 1, c: 0}}
      override = %MyStruct{attrs: %{c: 2, e: 4}}

      assert deep_merge(original, override) == %MyStruct{attrs: %{b: 1, c: 2, e: 4}}
    end

    test "the default derived implementation deeply merges structs" do
      original = %Derived{attrs: %{b: 1, c: 0}}
      override = %Derived{attrs: %{c: 2, e: 4}}

      assert deep_merge(original, override) == %Derived{attrs: %{b: 1, c: 2, e: 4}}
    end

    test "doesn't merge two different structs that both have derived the implementation" do
      original = %Derived{attrs: %{b: 1, c: 0}}
      override = %Derived2{attrs: %{c: 2, e: 4}}

      assert deep_merge(original, override) == override
    end

    test "merging when default derived also works non top level" do
      original = %{a: %Derived{attrs: %{b: 1, a: 0}}}
      override = %{a: %Derived{attrs: %{c: 2, a: 42}}}

      assert deep_merge(original, override) == %{a: %Derived{attrs: %{a: 42, b: 1, c: 2}}}
    end

    test "merging when default derived for different structs also doesn't work top level" do
      original = %{a: %Derived{attrs: %{b: 1, a: 0}}}
      override = %{a: %Derived2{attrs: %{c: 2, a: 42}}}

      assert deep_merge(original, override) == override
    end

    test "doesn't merge structs without the protocol implemented" do
      original = %{a: %MyStruct{attrs: %{b: 1}}}
      override = %{a: %User{attrs: %{c: 2}}}
      assert deep_merge(original, override) == override
    end

    test "doesn't attempt to merge maps and structs" do
      with_map = %{a: %{attrs: %{b: 1}}}
      with_struct = %{a: %User{attrs: %{c: 2}}}

      assert deep_merge(with_map, with_struct) == with_struct
      assert deep_merge(with_struct, with_map) == with_map
    end

    test "uses override semantics when mixing maps and kwlists" do
      assert deep_merge(%{a: 1}, b: 2) == [b: 2]
      assert deep_merge([b: 2], %{a: 1}) == %{a: 1}
    end

    if not @skip_incompatible_type_tests do
      test "errors out with incompatible types" do
        assert_incompatible(fn -> deep_merge(%{a: 1}, 2) end)
        assert_incompatible(fn -> deep_merge(2, %{b: 2}) end)
        assert_incompatible(fn -> deep_merge(1, 2) end)
        assert_incompatible(fn -> deep_merge(:atom, :other_atom) end)
      end
    end
  end

  describe ".deep_merge/3" do
    def kwlist_avoider do
      fn
        _, original, override when is_list(original) and is_list(override) ->
          override

        _, _original, _override ->
          DeepMerge.continue_deep_merge()
      end
    end

    test "can successfully avoid marging kwlists" do
      assert deep_merge([a: :b], [c: :d], kwlist_avoider()) == [c: :d]
      assert deep_merge(%{a: :b}, %{c: :d}, kwlist_avoider()) == %{a: :b, c: :d}
      base = %{a: [b: 1], c: %{d: 1, e: %{f: 2}}}
      override = %{a: [c: 3], c: %{e: %{g: 10}}}
      expected = %{a: [c: 3], c: %{d: 1, e: %{f: 2, g: 10}}}
      assert deep_merge(base, override, kwlist_avoider()) == expected
    end

    def number_adder do
      fn
        _, original, override when is_number(original) and is_number(override) ->
          original + override

        _, _original, _override ->
          DeepMerge.continue_deep_merge()
      end
    end

    test "optional function can be used to add numbers if desired" do
      assert deep_merge(
               %{a: 1, b: [c: 2]},
               %{a: -1, b: [c: 5, d: 1], e: ""},
               number_adder()
             ) == %{a: 0, b: [c: 7, d: 1], e: ""}
    end

    test "uses override semantics when mixing maps and kwlists" do
      assert deep_merge(%{a: 1}, [b: 2], number_adder()) == [b: 2]
      assert deep_merge([b: 2], %{a: 1}, number_adder()) == %{a: 1}
    end

    if not @skip_incompatible_type_tests do
      test "errors out with incompatible types" do
        assert_incompatible(fn -> deep_merge(%{a: 1}, 2, number_adder()) end)
        assert_incompatible(fn -> deep_merge(2, %{b: 2}, number_adder()) end)
        assert_incompatible(fn -> deep_merge(1, 2, number_adder()) end)
        assert_incompatible(fn -> deep_merge(:atom, :other_atom, number_adder()) end)
      end
    end
  end

  if not @skip_incompatible_type_tests do
    defp assert_incompatible(function) do
      assert_raise FunctionClauseError, function
    end
  end
end
