defmodule BezgelorWorld.Quest.TanglevineCagesTest do
  @moduledoc """
  The captured explorers of Tanglevine Village in Farside's Bio-Dome 4 ("Explorer Extraction", Exile Quest2 7732; "Blown
  Cover", Dominion 7733), as a recording of the retail quest shows them: an explorer of the player's side in each shut cage,
  who thanks the player and runs off once the cage is open (`BezgelorWorld.Scripts.TanglevineCages`), and the explorers on
  the cliffs before they were caught and after they were freed.

  The zone runs every script a live server has bound to it, on the zone's own spawns.
  """
  use BezgelorWorld.ScriptCase, async: false

  # A zone of world 1421 can take up to a minute to load on a loaded machine, and the setup counts in the test's time.
  @moduletag timeout: 240_000

  alias BezgelorWorld.Quest.MemoryStore
  alias BezgelorWorld.Script.Context

  @cage 38_508
  @exile %{faction: 167, race: 1, before: 7720, quest: 7732, explorers: [38_494, 38_495, 38_496]}
  @dominion %{
    faction: 166,
    race: 5,
    before: 7721,
    quest: 7733,
    explorers: [38_497, 38_498, 38_499]
  }
  @chua 38_497
  @middle {1090.0, -957.0, -1540.0}
  # LocalizedText, heard after each door in the recording.
  @chua_line 368_845
  @lines [368_831, 368_833, 368_835, 368_840, 368_841, 368_844]
  @patience 30_000

  # An explorer stands within 1.5 m of the middle of the twelve cages.
  @in_cage 1.5
  # Where the recording's stands, on the ridge left of the waterfall (1:22), as the client shows that place.
  @filmed {1173.0, -957.73, -1440.0}

  setup do
    zone =
      start_zone(
        world_id: 1421,
        instance_id: 900_000 + System.unique_integer([:positive]),
        # (as on a live server)
        scripts: nil,
        load_timeout: 240_000
      )

    calm(zone)
    {:ok, zone: zone}
  end

  test "a player sees the explorers of their own side: on the cliffs, then in the shut cages, then on the cliffs again",
       c do
    cages = units(c.zone, [@cage])
    assert length(cages) == 12

    for side <- [@exile, @dominion] do
      free = [join(c, side, []), join(c, side, [{side.before, 1, []}])]

      caught = [
        join(c, side, [{side.before, 3, []}]),
        join(c, side, [{side.before, 3, []}, {side.quest, 1, []}])
      ]

      freed = join(c, side, [{side.before, 3, []}, {side.quest, 3, []}])

      for p <- free ++ [freed] do
        seen = explorers(c, p)
        assert length(seen) >= 14, "#{length(seen)} explorers on the cliffs"

        assert Enum.any?(seen, &(Context.distance(&1.entity.position, @filmed) < 1.0)),
               "nobody where the recording has one"

        assert strangers(seen, side) == []

        assert Enum.all?(seen, &(nearest(&1, cages) > 10.0)),
               "an explorer in a cage of somebody who has none to free"
      end

      for p <- caught do
        seen = explorers(c, p)
        assert strangers(seen, side) == []
        # One in each cage, and nobody anywhere else.
        assert length(seen) == 12
        for cage <- cages, do: assert([_] = Enum.filter(seen, &(apart(&1, cage) < @in_cage)))
      end
    end
  end

  test "no explorer stands in another, and none of Thayd's stands on Farside", c do
    assert units(c.zone, [19_995]) == []
    seen = units(c.zone, @exile.explorers ++ @dominion.explorers)

    # (the two sides' share their places: no player sees both)
    for side <- [@exile, @dominion] do
      own = Enum.filter(seen, &(&1.entity.creature_id in side.explorers))
      for a <- own, b <- own, a.entity.guid < b.entity.guid, do: assert(apart(a, b) > 3.0)
    end
  end

  test "an opened cage stays open, and its explorer thanks the player and runs out of the door",
       c do
    p = join(c, @dominion, [{7721, 3, []}, {7733, 1, []}])
    other = join(c, @dominion, [{7721, 3, []}, {7733, 1, []}])
    cages = units(c.zone, [@cage])
    # (the first steps of the run are made; what ends it waits to be fired here)
    hold_timers(c.zone, script(c.zone, "TanglevineCages").id, 2_500)

    for {cage, i} <- Enum.with_index(Enum.take(cages, 3)) do
      [caged] = Enum.filter(explorers(c, p), &(apart(&1, cage) < @in_cage))
      open(c, p, cage)
      assert eventually(fn -> objectives(p.id, 7733) == [i + 1] end, @patience)

      # The one in the cage is gone from the player's view, and one the player alone sees stands where that one stood.
      assert eventually(fn -> length(out(c, p)) == 1 end, @patience)
      [freed] = out(c, p)
      assert hidden?(c, p, caged.entity.guid)
      assert freed.entity.creature_id == caged.entity.creature_id
      assert freed.entity.display_info == caged.entity.display_info
      assert apart(freed, caged) < 0.5

      # The line of their kind.
      assert eventually(fn -> length(said(c)) == i + 1 end, @patience)
      line = List.last(said(c))

      if freed.entity.creature_id == @chua,
        do: assert(line == [{:text_id, @chua_line}]),
        else: assert(line == Enum.map(@lines, &{:text_id, &1}))

      # The door is where the cage looks, and the run goes straight out of it.
      assert eventually(
               fn ->
                 [freed] = out(c, p)
                 Context.distance(freed.entity.position, cage.entity.position) > 8.0
               end,
               @patience
             )

      [freed] = out(c, p)
      assert ahead?(cage, freed.entity.position)

      trigger(c.zone, "TanglevineCages", :on_timer, [
        {:gone, {:freed, p.guid, cage.entity.guid}},
        nil
      ])

      assert eventually(fn -> out(c, p) == [] end, @patience)

      # The open cage stays, also once its look for done has played.
      send(pid(c.zone), {:done_look_over, p.guid, cage.entity.guid})
      refute hidden?(c, p, cage.entity.guid)

      # For everybody else the explorer is in there still.
      refute hidden?(c, other, caged.entity.guid)
    end

    assert script_errors(c.zone) == []
  end

  test "the eighth cage ends the step, and its explorer still thanks the player", c do
    cages = units(c.zone, [@cage])

    bits =
      for cage <- Enum.take(cages, 7),
          reduce: 0,
          do: (acc -> Bitwise.bor(acc, Bitwise.bsl(1, idx(cage))))

    p = join(c, @exile, [{7720, 3, []}, {7732, 1, [7], %{0 => bits}}])
    assert length(explorers(c, p)) == 5

    open(c, p, Enum.at(cages, 7))
    assert eventually(fn -> quest(p.id, 7732).state == 2 end, @patience)
    assert eventually(fn -> length(out(c, p)) == 1 and length(said(c)) == 1 end, @patience)
    assert said(c) == [Enum.map(@lines, &{:text_id, &1})]
    assert eventually(fn -> out(c, p) == [] end, @patience)
    # The step is done: the cages left are empty, and nobody is on the cliffs before the hand-in.
    assert explorers(c, p) == []
    assert script_errors(c.zone) == []
  end

  # -- helpers -------------------------------------------------------------------------------------

  # The Skeech of the village leave the player alone: who is hit at a cage does not get it open.
  defp calm(zone) do
    :sys.replace_state(pid(zone), fn state ->
      update_in(state.zone_creatures.creatures, fn creatures ->
        Map.new(creatures, fn {guid, unit} ->
          near? = Context.distance(unit.entity.position, @middle) < 300.0
          {guid, if(near?, do: Map.put(unit, :script_flags, %{passive: true}), else: unit)}
        end)
      end)
    end)
  end

  defp join(c, side, quests) do
    id = 87_000 + 10 * System.unique_integer([:positive])
    MemoryStore.reset(id)
    on_exit(fn -> MemoryStore.reset(id) end)

    for q <- quests do
      {quest, state, objectives, checklist} =
        case q do
          {quest, state, objectives} -> {quest, state, objectives, %{}}
          q -> q
        end

      MemoryStore.save_quest(id, %{
        id: quest,
        state: state,
        flags: 2,
        objectives: if(objectives == [], do: [0], else: objectives),
        checklist: checklist,
        reset: nil
      })
    end

    guid =
      enter(c.zone, connection(),
        id: id,
        position: @middle,
        character: [level: 29, faction_id: side.faction, race: side.race]
      )

    %{id: id, guid: guid}
  end

  # The cage's door opened: its cast goes to the end.
  defp open(c, p, cage) do
    {x, y, z} = cage.entity.position
    {fx, fz} = forward(cage)
    Instance.player_moved(c.zone, p.guid, {x + 2.5 * fx, y, z + 2.5 * fz}, nil)
    BezgelorWorld.ClientGate.assert_offered(c.zone, p.guid, cage)
    Instance.activate_unit(c.zone, p.guid, cage.entity.guid, :cast, 1)
  end

  # What of `ids` the zone's data placed, in spawn order.
  defp units(zone, ids) do
    for {_, u} <- state(zone).zone_creatures.creatures,
        u.entity.creature_id in ids,
        u.spawn_def[:only_for] == nil,
        do: u
  end

  defp explorers(c, p) do
    for u <- units(c.zone, @exile.explorers ++ @dominion.explorers),
        not hidden?(c, p, u.entity.guid),
        do: u
  end

  # Who of `units` is not of the side, by creature.
  defp strangers(units, side),
    do: for(%{entity: %{creature_id: id}} <- units, id not in side.explorers, uniq: true, do: id)

  # The freed, whom this player alone sees.
  defp out(c, p) do
    for {_, u} <- state(c.zone).zone_creatures.creatures, u.spawn_def[:only_for] == p.guid, do: u
  end

  defp said(c),
    do: for({_, {:say, {:spawned, {:freed, _, _}}, lines}} <- actions(c.zone), do: lines)

  defp nearest(u, others), do: others |> Enum.map(&apart(u, &1)) |> Enum.min()
  defp apart(a, b), do: Context.distance(a.entity.position, b.entity.position)

  # The way a unit looks, on the ground.
  defp forward(%{entity: %{rotation: {yaw, _, _}}}), do: {-:math.sin(yaw), -:math.cos(yaw)}

  # Within 10 degrees of straight out of the door?
  defp ahead?(cage, {x, _, z}) do
    {cx, _, cz} = cage.entity.position
    {fx, fz} = forward(cage)
    {dx, dz} = {x - cx, z - cz}
    (dx * fx + dz * fz) / :math.sqrt(dx * dx + dz * dz) > :math.cos(:math.pi() / 18)
  end

  defp idx(unit), do: unit.spawn_def.quest_checklist_idx
  defp quest(id, quest), do: Enum.find(MemoryStore.load(id), &(&1.id == quest))
  defp objectives(id, quest), do: quest(id, quest).objectives

  defp hidden?(c, p, unit), do: MapSet.member?(Instance.hidden_units(c.zone, p.guid), unit)

  defp state(zone), do: :sys.get_state(pid(zone), @patience)
  defp pid({world, instance}), do: GenServer.whereis(Instance.via_tuple(world, instance))
end
