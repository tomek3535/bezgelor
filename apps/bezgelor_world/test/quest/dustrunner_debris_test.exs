defmodule BezgelorWorld.Quest.DustrunnerDebrisTest do
  @moduledoc """
  The Dustrunner Debris (Creature2 27950) of "Into the Void" (Farside; Exile Quest2 6178, Dominion 6516): in two recordings
  of the retail quest the wreckage lies alone in the snow, and searching it springs a trap
  (`BezgelorWorld.Scripts.DustrunnerDebris`).

  The zone runs every script a live server has bound to it, on the zone's own spawns.
  """
  use BezgelorWorld.ScriptCase, async: false

  # A zone of world 1421 can take up to a minute to load on a loaded machine, and the setup counts in the test's time.
  @moduletag timeout: 240_000

  alias BezgelorWorld.Quest.MemoryStore
  alias BezgelorWorld.Script.Context

  @debris 27_950
  @mine 28_306
  @small_mine 28_309
  @flamethrower 28_310
  @turning_flamethrower 28_322
  @traps [@mine, @small_mine, @flamethrower, @turning_flamethrower]
  @kinds [:mine, :ring, :flamethrower, :mine_and_flamethrowers]
  # Who is in no fight heals half a percent every quarter second: the second a slow machine may take to read a hit.
  @healed 0.02
  @patience 30_000

  setup do
    id = 87_000 + 10 * System.unique_integer([:positive])
    MemoryStore.reset(id)
    on_exit(fn -> MemoryStore.reset(id) end)

    zone =
      start_zone(
        world_id: 1421,
        instance_id: 900_000 + System.unique_integer([:positive]),
        # (as on a live server)
        scripts: nil,
        load_timeout: 240_000
      )

    MemoryStore.save_quest(id, %{id: 6178, state: 1, flags: 2, objectives: [1, 0, 0], reset: nil})
    debris = zone |> units([@debris]) |> Enum.min_by(& &1.entity.guid)
    {x, y, z} = debris.entity.position

    guid =
      enter(zone, connection(),
        id: id,
        position: {x + 2.0, y, z},
        character: [level: 32, faction_id: 167, race: 1]
      )

    {:ok, zone: zone, id: id, guid: guid, debris: debris}
  end

  test "no trap stands at the debris until it is searched, and a search springs one of the kinds filmed",
       c do
    assert units(c.zone, @traps) == []
    script = script(c.zone, "DustrunnerDebris")
    hold_timers(c.zone, script.id, 1)

    BezgelorWorld.ClientGate.assert_offered(c.zone, c.guid, c.debris)
    Instance.activate_unit(c.zone, c.guid, c.debris.entity.guid, :cast, 1)
    assert eventually(fn -> Enum.at(objectives(c.id), 1) == 1 end, @patience)

    guid = c.debris.entity.guid
    assert eventually(fn -> sprung(c) != [] end, @patience)
    assert [{^guid, player, kind}] = sprung(c)
    assert kind in [nil | @kinds]
    assert player == c.guid
  end

  test "of twelve searches the recordings show four flamethrowers, three rings, three with both, one mine and one nothing" do
    chances = BezgelorWorld.Scripts.DustrunnerDebris.chances()

    assert Enum.frequencies(chances) == %{
             :flamethrower => 4,
             :ring => 3,
             :mine_and_flamethrowers => 3,
             :mine => 1,
             nil => 1
           }
  end

  test "the mine lies where the debris was and blows up three seconds later", c do
    spring(c, :mine)
    assert [mine] = await_units(c, [@mine])
    assert apart(mine, c.debris) < 0.5
    # 40 % of the health of who stands within its 12 m.
    assert about?(lost(c), 0.40)
    assert gone(c)
  end

  test "the ring of mines leaves the middle clear", c do
    # (the player beside one of them, not in the middle)
    {x, y, z} = c.debris.entity.position
    Instance.player_moved(c.zone, c.guid, {x, y, z - 10.0}, nil)
    spring(c, :ring)
    ring = await_units(c, [@small_mine], 5)
    for mine <- ring, do: assert_in_delta(flat(mine, c.debris), 12.0, 0.1)
    assert evenly?(ring, c.debris)
    assert about?(lost(c), 0.75)
    assert gone(c)
  end

  test "nobody in the middle of the ring is hurt", c do
    spring(c, :ring)
    await_units(c, [@small_mine], 5)
    assert gone(c)
    assert health(c) == 1.0
  end

  test "the flamethrower burns at once, at who searched", c do
    spring(c, :flamethrower)
    assert [flamethrower] = await_units(c, [@flamethrower])
    assert apart(flamethrower, c.debris) < 0.5
    assert facing?(flamethrower, player_position(c))
    # A tenth a pulse, twice a second, for five seconds.
    assert about?(lost(c, 1_500), 0.10)
    assert gone(c)
    assert units(c.zone, [@debris]) != []
  end

  test "a small mine in the middle and five flamethrowers round it that turn", c do
    spring(c, :mine_and_flamethrowers)
    assert [mine] = await_units(c, [@small_mine])
    assert apart(mine, c.debris) < 0.5
    ring = await_units(c, [@turning_flamethrower], 5)
    for f <- ring, do: assert_in_delta(flat(f, c.debris), 10.0, 0.1)
    assert evenly?(ring, c.debris)
    # Each looks at the middle first.
    for f <- ring, do: assert(facing?(f, c.debris.entity.position, :spawned))

    # The mine's blast takes 75 % of who stands in the middle, where no flame reaches.
    assert about?(lost(c), 0.75)
    assert gone(c)
  end

  test "the five flamethrowers' hit areas turn with them", c do
    # Four metres from the one nearest to the player, on its left: its flames reach there after the first fifth of a turn
    # only. (The mine's blast does not.)
    {x, y, z} = c.debris.entity.position
    {fx, fz} = {x, z - 10.0}
    yaw = :math.atan2(fx - x, fz - z) + 79 * :math.pi() / 180

    Instance.player_moved(
      c.zone,
      c.guid,
      {fx - 4 * :math.sin(yaw), y, fz - 4 * :math.cos(yaw)},
      nil
    )

    spring(c, :mine_and_flamethrowers)
    ring = await_units(c, [@turning_flamethrower], 5)
    near = Enum.min_by(ring, &Context.distance(&1.entity.position, player_position(c)))
    refute facing?(near, player_position(c), :spawned)
    # 40 % a pulse.
    assert about?(lost(c), 0.40)
    assert gone(c)

    # Two turns to the left in the five seconds they burn.
    turns = for {_, {:turn, {:spawned, _}, radians, ms}} <- actions(c.zone), do: {radians, ms}
    assert_in_delta turns |> Enum.map(&elem(&1, 0)) |> Enum.sum(), 4 * :math.pi(), 0.001
    assert turns |> Enum.map(&elem(&1, 1)) |> Enum.sum() == 5_000
  end

  # -- helpers -------------------------------------------------------------------------------------

  # The trap of that kind sprung at the debris, as its search does.
  defp spring(c, kind) do
    at = c.debris.entity

    trigger(c.zone, "DustrunnerDebris", :on_timer, [
      {:spring, at.guid, c.guid},
      {kind, at.position}
    ])
  end

  # What the script was going to spring: `{debris, player, kind}`.
  defp sprung(c) do
    for {_, {:timer, {:spring, debris, player}, _ms, {kind, _at}}} <- actions(c.zone),
        do: {debris, player, kind}
  end

  defp await_units(c, ids, n \\ 1) do
    assert eventually(fn -> length(units(c.zone, ids)) == n end, 5_000)
    units(c.zone, ids)
  end

  defp gone(c), do: eventually(fn -> units(c.zone, @traps) == [] end, 10_000)

  # The share of the health a player loses at the first blast.
  defp lost(c, within \\ 6_000) do
    assert eventually(fn -> health(c) < 1.0 end, within)
    1 - health(c)
  end

  # A hit varies by some percent.
  defp about?(lost, share), do: lost > share * 0.9 - @healed and lost < share * 1.1

  defp evenly?(units, %{entity: %{position: {x, _, z}}}) do
    angles =
      units
      |> Enum.map(fn %{entity: %{position: {ux, _, uz}}} -> :math.atan2(uz - z, ux - x) end)
      |> Enum.sort()

    Enum.zip(angles, tl(angles))
    |> Enum.all?(fn {a, b} -> abs(b - a - 2 * :math.pi() / length(units)) < 0.02 end)
  end

  defp facing?(unit, at, which \\ :now)

  defp facing?(unit, {tx, _, tz}, which) do
    {x, _, z} = unit.entity.position

    view = Context.creature_view(unit)
    {yaw, _, _} = if which == :spawned, do: view.spawn_rotation, else: view.rotation
    want = :math.atan2(x - tx, z - tz)
    :math.cos(yaw - want) > 0.99
  end

  defp units(zone, ids) do
    for {_, u} <- state(zone).zone_creatures.creatures, u.entity.creature_id in ids, do: u
  end

  defp apart(a, b), do: Context.distance(a.entity.position, b.entity.position)

  defp flat(%{entity: %{position: {ax, _, az}}}, %{entity: %{position: {bx, _, bz}}}),
    do: :math.sqrt((ax - bx) ** 2 + (az - bz) ** 2)

  defp player(c), do: state(c.zone).entities[c.guid]
  defp player_position(c), do: player(c).position

  # Of the player's whole.
  defp health(c), do: player(c).health / player(c).max_health
  defp objectives(id), do: Enum.find(MemoryStore.load(id), &(&1.id == 6178)).objectives

  defp state({world, instance}),
    do: :sys.get_state(GenServer.whereis(Instance.via_tuple(world, instance)), @patience)
end
