import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'dart:async';
import 'package:google_fonts/google_fonts.dart';

// --- IMPORTS ---
import 'district_places_screen.dart';
import 'temple_detail_screen.dart'; 

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({Key? key}) : super(key: key);

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int activeTab = 0; 
  String searchQuery = '';
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  List<Map<String, dynamic>> districts = [];
  List<Map<String, dynamic>> users = [];
  List<Map<String, dynamic>> notifications = [];
  Map<String, String> _projectNamesCache = {}; 
  bool isLoading = true;

  StreamSubscription? _projectsSubscription;
  StreamSubscription? _usersSubscription;
  StreamSubscription? _requestsSubscription; 

  @override
  void initState() {
    super.initState();
    _startRealTimeListeners();
  }

  @override
  void dispose() {
    _projectsSubscription?.cancel();
    _usersSubscription?.cancel();
    _requestsSubscription?.cancel();
    super.dispose();
  }

  void _startRealTimeListeners() {
    setState(() => isLoading = true);

    // 1. Listen to Projects (Cache names for notifications)
    _projectsSubscription = FirebaseFirestore.instance
        .collection('projects')
        .snapshots()
        .listen((projectsSnap) {
      
      for (var doc in projectsSnap.docs) {
        _projectNamesCache[doc.id] = (doc.data()['place'] ?? 'Unknown Project').toString();
      }

      // 2. Listen to Users
      _usersSubscription?.cancel();
      _usersSubscription = FirebaseFirestore.instance
          .collection('users')
          .snapshots()
          .listen((usersSnap) {
        _processDashboardData(projectsSnap, usersSnap);
      });
    });

    // 3. Listen to Completion Requests (FIXED: Removed 'orderBy' to prevent Index Error)
    _requestsSubscription = FirebaseFirestore.instance
        .collection('project_completion_requests')
        .where('status', isEqualTo: 'pending')
        .snapshots()
        .listen((requestsSnap) {
      
      print("🔔 NOTIFICATION ALERT: Found ${requestsSnap.docs.length} pending requests"); // Debug Print
      _processNotifications(requestsSnap);
      
    }, onError: (e) {
      print("🔥 FIREBASE ERROR: $e"); // Print error if any
    });
  }

  void _processNotifications(QuerySnapshot snap) {
    List<Map<String, dynamic>> newNotifications = [];
    
    for (var doc in snap.docs) {
      final data = doc.data() as Map<String, dynamic>;
      final projectId = data['projectId'] ?? '';
      
      final projectName = _projectNamesCache[projectId] ?? 'Project #$projectId';
      
      newNotifications.add({
        'id': doc.id, 
        'type': 'completion_request',
        'projectId': projectId,
        'message': 'Completion Request: $projectName',
        'time': data['createdAt'], // Store raw timestamp for sorting
        'read': false,
      });
    }

    // Sort manually in Dart (Newest First)
    newNotifications.sort((a, b) {
      Timestamp tA = a['time'] is Timestamp ? a['time'] : Timestamp.now();
      Timestamp tB = b['time'] is Timestamp ? b['time'] : Timestamp.now();
      return tB.compareTo(tA);
    });

    if (mounted) {
      setState(() {
        notifications = newNotifications;
      });
    }
  }

  String _formatTime(dynamic timestamp) {
    if (timestamp == null) return 'Just now';
    if (timestamp is Timestamp) {
      final dt = timestamp.toDate();
      return "${dt.hour}:${dt.minute.toString().padLeft(2, '0')}";
    }
    return 'Just now';
  }

  void _processDashboardData(QuerySnapshot projectsSnap, QuerySnapshot usersSnap) {
    try {
      final Set<String> idsWithOngoing = {};
      final Set<String> idsWithProposals = {};
      final Map<String, Map<String, dynamic>> byDistrict = {};

      for (final doc in projectsSnap.docs) {
        final data = doc.data() as Map<String, dynamic>;
        final String dName = (data['district'] ?? '').toString().trim();
        final String uId = (data['userId'] ?? '').toString().trim();
        final String status = (data['status'] ?? 'pending').toString().toLowerCase();
        final bool isSanctioned = data['isSanctioned'] == true;

        if (uId.isNotEmpty) {
          idsWithProposals.add(uId);
          if (isSanctioned || status == 'ongoing') {
            idsWithOngoing.add(uId);
          }
        }

        if (dName.isEmpty || dName.toLowerCase() == 'null') continue;

        final entry = byDistrict.putIfAbsent(dName, () {
          return <String, dynamic>{
            'id': dName,
            'name': dName,
            'places': 0,
            'newRequests': 0,
            '_placeSet': <String>{},
          };
        });

        final placeName = (data['place'] ?? '').toString();
        if (placeName.isNotEmpty) {
          (entry['_placeSet'] as Set<String>).add(placeName);
          entry['places'] = (entry['_placeSet'] as Set<String>).length;
        }

        if (!isSanctioned && status == 'pending') {
          entry['newRequests'] = (entry['newRequests'] as int) + 1;
        }
      }

      final List<Map<String, dynamic>> allUsers = usersSnap.docs.map((doc) {
        final data = doc.data() as Map<String, dynamic>;
        final String currentUserId = doc.id;
        
        String sanitize(dynamic value) {
          if (value == null) return 'Not Assigned';
          String valStr = value.toString().trim();
          if (valStr.isEmpty || valStr.toLowerCase() == 'null') return 'Not Assigned';
          return valStr;
        }

        return {
          'id': currentUserId,
          'name': data['name'] ?? data['contactName'] ?? 'Unknown User',
          'phone': data['phone'] ?? data['phoneNumber'] ?? 'N/A',
          'district': sanitize(data['district']),
          'taluk': sanitize(data['taluk']),
          'isOngoing': idsWithOngoing.contains(currentUserId),
          'hasProposal': idsWithProposals.contains(currentUserId),
        };
      }).toList();

      allUsers.sort((a, b) => a['name'].toString().toLowerCase().compareTo(b['name'].toString().toLowerCase()));

      if (mounted) {
        setState(() {
          districts = byDistrict.values.toList();
          districts.sort((a, b) {
            int countA = a['newRequests'] as int;
            int countB = b['newRequests'] as int;
            if (countB != countA) return countB.compareTo(countA);
            return a['name'].toString().compareTo(b['name'].toString());
          });
          users = allUsers;
          isLoading = false;
        });
      }
    } catch (e) {
      debugPrint('Error processing data: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: const Color(0xFFFFF7E8),
      endDrawer: _buildNotificationsDrawer(),
      body: Builder(
        builder: (innerContext) {
          return Column(
            children: [
              _buildHeader(innerContext),
              Expanded(
                child: isLoading
                    ? const Center(child: CircularProgressIndicator(color: Color(0xFF6D1B1B)))
                    : Column(
                        children: [
                          _buildSearchBar(),
                          Expanded(child: activeTab == 0 ? _buildDistrictsList() : _buildUsersList()),
                        ],
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(colors: [Color(0xFF6D1B1B), Color(0xFF4A1010)]),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.menu, color: Color(0xFFFFF4D6)), 
                        onPressed: _showAdminMenu
                      ),
                      const SizedBox(width: 8),
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Admin Dashboard', style: TextStyle(color: Color(0xFFFFF4D6), fontSize: 20, fontWeight: FontWeight.bold)),
                          Text('Real-time Monitoring', style: TextStyle(color: Color(0xFFD4AF37), fontSize: 13)),
                        ],
                      ),
                    ],
                  ),
                  _buildNotificationIcon(),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(child: _buildTab('Projects', Icons.location_on, 0)),
                  const SizedBox(width: 8),
                  Expanded(child: _buildTab('Users', Icons.people, 1)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNotificationIcon() {
    return Stack(
      children: [
        IconButton(
          icon: const Icon(Icons.notifications, color: Color(0xFFFFF4D6)),
          onPressed: () {
            _scaffoldKey.currentState?.openEndDrawer();
          },
        ),
        if (notifications.isNotEmpty)
          Positioned(
            right: 8,
            top: 8,
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: const BoxDecoration(color: Color(0xFFD4AF37), shape: BoxShape.circle),
              constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
              child: Text(
                '${notifications.length}', 
                style: const TextStyle(color: Color(0xFF6D1B1B), fontSize: 10, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: TextField(
        onChanged: (value) => setState(() => searchQuery = value),
        decoration: InputDecoration(
          hintText: activeTab == 0 ? 'Search districts...' : 'Search name or phone...',
          hintStyle: const TextStyle(color: Color(0xFF4A1010), fontSize: 14),
          prefixIcon: const Icon(Icons.search, color: Color(0xFF6D1B1B)),
          filled: true,
          fillColor: const Color(0xFFFFFBF2),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: Color(0xFFB8962E))),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: Color(0xFFD4AF37), width: 2)),
        ),
      ),
    );
  }

  Widget _buildTab(String label, IconData icon, int index) {
    final isActive = activeTab == index;
    return GestureDetector(
      onTap: () => setState(() {
        activeTab = index;
        searchQuery = '';
      }),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: isActive ? const Color(0xFFD4AF37) : const Color(0xFFB8962E).withOpacity(0.3),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18, color: isActive ? const Color(0xFF6D1B1B) : Colors.white),
            const SizedBox(width: 8),
            Text(label, style: TextStyle(color: isActive ? const Color(0xFF6D1B1B) : Colors.white, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }

  Widget _buildDistrictsList() {
    final filtered = districts.where((d) => d['name'].toString().toLowerCase().contains(searchQuery.toLowerCase())).toList();
    if (filtered.isEmpty) return const Center(child: Text("No districts found"));

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: filtered.length,
      itemBuilder: (context, index) {
        final district = filtered[index];
        return Card(
          color: Colors.white,
          elevation: (district['newRequests'] ?? 0) > 0 ? 4 : 1,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          margin: const EdgeInsets.only(bottom: 12),
          child: ListTile(
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => DistrictPlacesScreen(districtId: district['id']))),
            title: Text(district['name'], style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF4A1010))),
            subtitle: Text('${district['places']} Places Registered'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if ((district['newRequests'] ?? 0) > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(color: const Color(0xFF6D1B1B), borderRadius: BorderRadius.circular(12)),
                    child: Text('${district['newRequests']} NEW', style: const TextStyle(color: Color(0xFFFFF4D6), fontSize: 11, fontWeight: FontWeight.bold)),
                  ),
                const Icon(Icons.chevron_right, color: Color(0xFFD4AF37)),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildUsersList() {
    final filtered = users.where((u) => 
      u['name'].toString().toLowerCase().contains(searchQuery.toLowerCase()) || 
      u['phone'].toString().toLowerCase().contains(searchQuery.toLowerCase())
    ).toList();

    if (filtered.isEmpty) return const Center(child: Text("No users found"));

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: filtered.length,
      itemBuilder: (context, index) {
        final user = filtered[index];
        return Card(
          color: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(user['name'], style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17, color: Color(0xFF4A1010))),
                              const SizedBox(width: 8),
                              if (user['isOngoing'] == true) 
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.green.shade50,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: Colors.green.shade700),
                                  ),
                                  child: Text("ONGOING", style: TextStyle(color: Colors.green.shade700, fontSize: 10, fontWeight: FontWeight.bold)),
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(user['phone'], style: const TextStyle(color: Color(0xFF6D1B1B), fontWeight: FontWeight.bold, fontSize: 14)),
                        ],
                      ),
                    ),
                    if (user['hasProposal'] == false)
                      const Text("(No Proposal)", style: TextStyle(color: Colors.grey, fontSize: 11, fontStyle: FontStyle.italic)),
                  ],
                ),
                const Divider(height: 24, thickness: 0.5),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildUserDetailRow(Icons.map, "District: ", user['district']),
                          const SizedBox(height: 6),
                          _buildUserDetailRow(Icons.location_city, "Taluk: ", user['taluk']),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => _confirmRemoveUser(user),
                      icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 22),
                    )
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildUserDetailRow(IconData icon, String label, String value) {
    return Row(
      children: [
        Icon(icon, size: 16, color: const Color(0xFFB8962E)),
        const SizedBox(width: 8),
        Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        Expanded(child: Text(value, style: const TextStyle(fontSize: 13, color: Colors.black87), overflow: TextOverflow.ellipsis)),
      ],
    );
  }

  void _confirmRemoveUser(Map<String, dynamic> user) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Delete User?"),
        content: Text("Permanently delete ${user['name']}?"),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text("Cancel")),
          TextButton(
            onPressed: () async {
              await FirebaseFirestore.instance.collection('users').doc(user['id']).delete();
              Navigator.pop(context);
            },
            child: const Text("Delete", style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  Widget _buildNotificationsDrawer() {
    return Drawer(
      backgroundColor: const Color(0xFFFFF7E8),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: const BoxDecoration(color: Color(0xFF6D1B1B)),
            child: SafeArea(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Notifications', style: TextStyle(color: Color(0xFFFFF4D6), fontSize: 18, fontWeight: FontWeight.bold)),
                  IconButton(icon: const Icon(Icons.close, color: Colors.white), onPressed: () => Navigator.pop(context)),
                ],
              ),
            ),
          ),
          Expanded(
            child: notifications.isEmpty 
              ? const Center(child: Text("No new updates"))
              : ListView.builder(
                  itemCount: notifications.length, 
                  itemBuilder: (context, index) {
                    final notif = notifications[index];
                    return ListTile(
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFF6D1B1B),
                        child: Icon(Icons.check_circle_outline, color: Colors.white),
                      ),
                      title: Text(notif['message'], style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
                      subtitle: Text(_formatTime(notif['time']), style: const TextStyle(fontSize: 12)),
                      onTap: () async {
                        // CLOSE DRAWER
                        Navigator.pop(context);
                        
                        // FETCH & NAVIGATE TO PROJECT
                        final String projectId = notif['projectId'];
                        if (projectId.isNotEmpty) {
                          try {
                            final doc = await FirebaseFirestore.instance.collection('projects').doc(projectId).get();
                            if (doc.exists && context.mounted) {
                              Navigator.push(
                                context, 
                                MaterialPageRoute(
                                  builder: (_) => TempleDetailScreen(
                                    templeId: projectId, 
                                    initialTempleData: doc.data()!
                                  )
                                )
                              );
                            }
                          } catch (e) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Error opening project: $e")));
                          }
                        }
                      },
                    );
                  }
                )
          ),
        ],
      ),
    );
  }

  void _showAdminMenu() {
    showModalBottomSheet(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.logout, color: Colors.red), 
              title: const Text('Logout'), 
              onTap: () => Navigator.pop(context),
            ),
          ],
        ),
      ),
    );
  }
}